import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/utils/danmaku.dart';

/// Only public episode metadata and comments. Never forward player headers.
class GamerDanmaku {
  static Future<Map> _data(String resource, int video) async {
    final response = await DioFactory.apiDio.get<Object>(
      'https://api.gamer.com.tw/anime/v1/$resource.php',
      queryParameters: {'videoSn': video, 'geo': 'TW,HK'},
    );
    final body = response.data;
    if (body is! Map || body['data'] is! Map) {
      throw const FormatException('动画疯暂时不可用');
    }
    return body['data'] as Map;
  }

  static Future<Map<int, int>> episodes(int acg, {int? wanted}) async {
    final response = await DioFactory.apiDio.get<List<int>>(
      'https://acg.gamer.com.tw/acgDetail.php',
      queryParameters: {'s': acg},
      options: Options(responseType: ResponseType.bytes),
    );
    final preview = await compute(_readPage, response.data ?? const <int>[]);
    if (preview.isEmpty || preview.containsKey(wanted)) return preview;
    // The ACG page only shows the first dozen episodes. Resolve the
    // full list using a known video, checking both series and edition.
    try {
      final anime = (await _data('video', preview.values.first))['anime'];
      if (anime is! Map || _id(anime['acgSn']) != acg) return preview;
      final groups = anime['episodes'];
      final index = anime['episodeIndex'] ?? 0;
      final rows = groups is Map ? groups[index.toString()] : null;
      if (rows is! List) return preview;
      final full = _unique([
        for (final row in rows.whereType<Map>())
          (_id(row['episode']), _id(row['videoSn'])),
      ]);
      if (preview.entries.every((e) => full[e.key] == e.value)) return full;
    } catch (_) {
      if (wanted != null) rethrow;
    }
    return preview;
  }

  static Future<List<DanmakuEntry>> comments(int video) async {
    final rows = (await _data('danmu', video))['danmu'];
    if (rows is! List) throw const FormatException('动画疯弹幕格式异常');
    return compute(_decode, rows);
  }
}

int _id(Object? value) => int.tryParse('$value') ?? 0;

Map<int, int> _unique(List<(int, int)> pairs) {
  final ids = <int, int>{};
  final ambiguous = <int>{};
  for (final (number, id) in pairs) {
    if (number <= 0 || id <= 0) continue;
    if (ids.putIfAbsent(number, () => id) != id) ambiguous.add(number);
  }
  ids.removeWhere((n, _) => ambiguous.contains(n));
  return ids;
}

Map<int, int> _readPage(List<int> bytes) {
  final document = html.parse(utf8.decode(bytes, allowMalformed: true));
  final pairs = <(int, int)>[];
  for (final link in document.querySelectorAll('.seasonACG a[href]')) {
    final uri = Uri.tryParse(link.attributes['href']!);
    if (uri == null ||
        uri.host != 'ani.gamer.com.tw' ||
        uri.path != '/animeVideo.php') {
      continue;
    }
    pairs.add((_id(link.text.trim()), _id(uri.queryParameters['sn'])));
  }
  return _unique(pairs);
}

List<DanmakuEntry> _decode(List rows) {
  final items = <DanmakuEntry>[];
  for (final row in rows.whereType<Map>()) {
    final time = double.tryParse(row['time'].toString());
    final text = row['text'];
    if (text is! String ||
        text.trim().isEmpty ||
        time == null ||
        !time.isFinite ||
        time < 0) {
      continue;
    }
    final rgb = int.tryParse(
      (row['color'] ?? '').toString().replaceFirst('#', ''),
      radix: 16,
    );
    items.add(
      DanmakuEntry(
        message: text,
        time: time / 10,
        type: switch (_id(row['position'])) {
          1 => 5,
          2 => 4,
          _ => 1,
        },
        color: generateDanmakuColor(
          rgb != null && rgb >= 0 && rgb <= 0xffffff ? rgb : 0xffffff,
        ),
        source: '[Gamer]',
      ),
    );
  }
  return items;
}
