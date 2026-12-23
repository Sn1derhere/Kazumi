import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/modules/danmaku/danmaku_search_response.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/request/apis/gamer_danmaku.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/danmaku.dart';
import 'package:xml/xml.dart';

/// The public TV build has no DanDanPlay credentials. Search an offline
/// bangumi-data snapshot, then fetch public metadata and comments by ID.
/// No video URL, search keyword, account, or DanDanPlay headers are sent.
class TvDanmaku {
  static bool get _bili =>
      GStorage.getSetting(SettingsKeys.danmakuBiliBiliSource);
  static bool get _gamer =>
      GStorage.getSetting(SettingsKeys.danmakuGamerSource);
  static bool get enabled => _bili || _gamer;
  // Picker IDs reserve negatives for ss numbers and up to 12 digits for md.
  // Episode IDs use positive CIDs and negative Gamer video numbers.
  static const _gamerBase = 1 << 40;
  static final _catalog = rootBundle
      .loadString('assets/danmaku/catalog.json')
      .then((text) => compute(_readCatalog, text));

  static Future<int> match(int bangumiId) async {
    if (bangumiId <= 0) return 0;
    final matches = (await _catalog).where((entry) => entry.bgm == bangumiId);
    // Some split seasons share an ID. Require an explicit choice for those.
    if (matches.length != 1) return 0;
    final item = matches.first;
    return ((_bili && item.media > 0) || (_gamer && item.gamer > 0))
        ? bangumiId
        : 0;
  }

  static Future<DanmakuSearchResponse> search(
    String title, {
    int? bangumiId,
  }) async {
    final query = title.trim().toLowerCase();
    final direct = RegExp(r'^(ss|md)([1-9][0-9]{0,11})$').firstMatch(query);
    if (direct != null && _bili) {
      final id = int.parse(direct[2]!);
      return DanmakuSearchResponse(
        animes: [
          // Negative values are direct season IDs, confined to this TV picker.
          DanmakuSearchAnime(
            animeId: direct[1] == 'ss' ? -id : id,
            animeTitle: 'BiliBili · $query',
            typeDescription: '查看分集',
          ),
        ],
        hasMore: false,
      );
    }
    final key = _normalize(query);
    final results = <_Series>[];
    if (key.isNotEmpty || bangumiId != null) {
      for (final entry in (await _catalog).reversed) {
        if (((_bili && entry.media > 0) || (_gamer && entry.gamer > 0)) &&
            (bangumiId != null
                ? entry.bgm == bangumiId
                : entry.aliases.any((s) => s.contains(key)))) {
          results.add(entry);
        }
      }
      results.sort((a, b) {
        final exactA = a.aliases.contains(key);
        final exactB = b.aliases.contains(key);
        if (exactA != exactB) return exactA ? -1 : 1;
        return b.year.compareTo(a.year);
      });
    }
    return DanmakuSearchResponse(
      animes: [
        for (final s in results.take(60)) ...[
          if (_bili && s.media > 0)
            DanmakuSearchAnime(
              animeId: s.media,
              animeTitle: s.title,
              typeDescription: 'BiliBili · ${s.year} · md${s.media}',
            ),
          if (_gamer && s.gamer > 0)
            DanmakuSearchAnime(
              animeId: _gamerBase + s.gamer,
              animeTitle: s.title,
              typeDescription: '动画疯 · ${s.year} · ${s.gamer}',
            ),
        ],
      ],
      hasMore: results.length > 60,
    );
  }

  static Future<Map> _get(String path, String key, int value) async {
    final response = await DioFactory.apiDio.get<Object>(
      'https://api.bilibili.com$path',
      queryParameters: {key: value},
    );
    final body = response.data;
    if (body is! Map || body['code'] != 0 || body['result'] is! Map) {
      throw const FormatException('分集信息暂时不可用');
    }
    return body['result'] as Map;
  }

  static Future<List<_Episode>> _list(int media, {int? wanted}) async {
    if (media > _gamerBase) {
      if (!_gamer) return [];
      final numbers = await GamerDanmaku.episodes(
        media - _gamerBase,
        wanted: wanted,
      );
      return [
        for (final e in numbers.entries)
          _Episode(
            e.key,
            DanmakuEpisode(episodeId: -e.value, episodeTitle: '第 ${e.key} 集'),
          ),
      ];
    }
    if (!_bili) return [];
    int season = -media;
    if (media > 0) {
      final meta = await _get('/pgc/review/user', 'media_id', media);
      season = int.tryParse('${meta['media']?['season_id']}') ?? 0;
    }
    if (season <= 0) return [];
    final data = await _get('/pgc/view/web/season', 'season_id', season);
    final rows = data['episodes'];
    if (rows is! List) return [];
    final episodes = <_Episode>[];
    for (final row in rows.whereType<Map>()) {
      final cid = int.tryParse('${row['cid']}') ?? 0;
      final title = '${row['title'] ?? ''}'.trim();
      final name = '${row['long_title'] ?? ''}'.trim();
      if (cid <= 0 ||
          '${row['badge']}'.contains('预告') ||
          title.contains('预告') ||
          name.startsWith('预告')) {
        continue;
      }
      final number = int.tryParse(title);
      final label = number == null ? title : '第 $number 集';
      episodes.add(
        _Episode(
          number,
          DanmakuEpisode(episodeId: cid, episodeTitle: '$label $name'.trim()),
        ),
      );
    }
    return episodes;
  }

  static Future<DanmakuEpisodeResponse> episodes(int media) async =>
      DanmakuEpisodeResponse(
        bangumiId: media,
        errorCode: 0,
        success: true,
        errorMessage: '',
        episodes: [for (final ep in await _list(media)) ep.item],
      );

  static Future<List<DanmakuEntry>> forEpisode(int bgm, int number) async {
    if (number <= 0 || bgm <= 0 || !enabled) return [];
    final matches = (await _catalog).where((s) => s.bgm == bgm);
    if (matches.length != 1) return [];
    final item = matches.first;
    final sources = [
      if (_bili && item.media > 0) item.media,
      if (_gamer && item.gamer > 0) _gamerBase + item.gamer,
    ];
    Object? failure;
    for (final media in sources) {
      try {
        final items = await _fetch(
          media,
          number,
        ).timeout(const Duration(seconds: 10));
        if (items.isNotEmpty) return items;
      } catch (error) {
        failure = error;
      }
    }
    if (failure != null) throw failure;
    return [];
  }

  static Future<List<DanmakuEntry>> _fetch(int media, int number) async {
    final episodes = await _list(media, wanted: number);
    final match = episodes.where((e) => e.number == number);
    if (match.length != 1) return [];
    return comments(match.first.item.episodeId);
  }

  static Future<List<DanmakuEntry>> comments(int cid) async {
    if (cid < 0 && _gamer) return GamerDanmaku.comments(-cid);
    if (cid <= 0 || !_bili) return [];
    final response = await DioFactory.apiDio.get<List<int>>(
      'https://comment.bilibili.com/$cid.xml',
      options: Options(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty) return [];
    return compute(
      decodeTvComments,
      data is Uint8List ? data : Uint8List.fromList(data),
    );
  }
}

String _normalize(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[\s·・：:!！?？,，。\-]+'), '');

class _Series {
  const _Series(
    this.bgm,
    this.media,
    this.gamer,
    this.year,
    this.title,
    this.aliases,
  );
  final int bgm, media, gamer;
  final String year, title;
  final List<String> aliases;
}

List<_Series> _readCatalog(String data) => [
  for (final row in (jsonDecode(data) as List).cast<List>())
    _Series(
      row[0],
      row[1],
      row[2],
      row[3],
      row[4],
      row.skip(4).cast<String>().map(_normalize).toList(),
    ),
];

class _Episode {
  const _Episode(this.number, this.item);
  final int? number;
  final DanmakuEpisode item;
}

List<DanmakuEntry> decodeTvComments(Uint8List bytes) {
  if (bytes.isEmpty) return [];
  if (bytes.length > 4 * 1024 * 1024) throw const FormatException('弹幕文件过大');
  // Dart HttpClient handles gzip on some platforms. Bili also sends raw
  // DEFLATE despite the deflate response header, or uncompressed XML.
  List<int> raw = bytes;
  if (bytes[0] == 0x1f && bytes.length > 1 && bytes[1] == 0x8b) {
    raw = gzip.decode(bytes);
  } else if (bytes.firstWhere((b) => b > 32, orElse: () => 0) != 0x3c &&
      bytes[0] != 0xef) {
    try {
      raw = zlib.decode(bytes);
    } on FormatException {
      raw = ZLibDecoder(raw: true).convert(bytes);
    }
  }
  if (raw.length > 10 * 1024 * 1024) throw const FormatException('弹幕文件过大');
  final doc = XmlDocument.parse(utf8.decode(raw, allowMalformed: true));
  if (doc.rootElement.name.local != 'i') throw const FormatException('无效的弹幕响应');
  final items = <DanmakuEntry>[];
  for (final element in doc.rootElement.findElements('d')) {
    final fields = element.getAttribute('p')?.split(',');
    if (fields == null || fields.length < 4) continue;
    final time = double.tryParse(fields[0]);
    final type = int.tryParse(fields[1]);
    final color = int.tryParse(fields[3]);
    if (time == null ||
        !time.isFinite ||
        time < 0 ||
        type == null ||
        type < 1 ||
        type > 5 ||
        color == null ||
        color < 0 ||
        color > 0xffffff) {
      continue;
    }
    final text = element.innerText;
    if (text.trim().isEmpty) continue;
    items.add(
      DanmakuEntry(
        message: text,
        time: time,
        type: type < 4 ? 1 : type,
        color: generateDanmakuColor(color),
        source: '[BiliBili]',
      ),
    );
  }
  return items;
}
