import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/request/apis/danmaku_api.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/tv.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  if (!isTvBuild) return;
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late PathProviderPlatform previous;
  final urls = <Uri>[];
  final xml = utf8.encode(
    '<?xml version="1.0"?><i>'
    '<d p="5.6,5,25,255,1,0,0,1">A &amp; B</d>'
    '<d p="bad">skip malformed</d>'
    '<d p="0,7,25,123,1,0,0,1">unsupported</d>'
    '<d p="1.25,1,18,16777215,1,0,0,1">测试</d></i>',
  );
  List<int> bytes = xml;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('kazumi_tv_dm_');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    Hive.init(dir.path);
    await GStorage.init();
    DioFactory.apiDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, next) {
          urls.add(request.uri);
          final Object data = switch (request.uri.path) {
            '/pgc/review/user' => {
              'code': 0,
              'result': {
                'media': {'season_id': 46089},
              },
            },
            '/pgc/view/web/season' => {
              'code': 0,
              'result': {
                'episodes': [
                  {'title': '8', 'long_title': '预告', 'cid': 88, 'badge': '预告'},
                  {'title': '1', 'long_title': '第一话', 'cid': 111},
                  {'title': '8', 'long_title': '第八话', 'cid': 888},
                  {'title': 'SP', 'long_title': '番外', 'cid': 999},
                ],
              },
            },
            '/888.xml' || '/111.xml' => Uint8List.fromList(bytes),
            _ => {
              'success': false,
              'errorMessage': 'Unexpected endpoint',
              'animes': [],
            },
          };
          next.resolve(
            Response(requestOptions: request, data: data, statusCode: 200),
          );
        },
      ),
    );
  });
  setUp(() {
    urls.clear();
    bytes = xml;
  });
  tearDownAll(() async {
    DioFactory.reset();
    await Hive.close();
    PathProviderPlatform.instance = previous;
    await dir.delete(recursive: true);
  });

  test(
    'TV without credentials matches the exact Bangumi ID and skips trailers',
    () async {
      final id = await DanmakuApi.getDanDanBangumiIDByBgmBangumiID(400602);
      expect(id, 21087073);
      bytes = ZLibEncoder(raw: true).convert(xml);
      final entries = await DanmakuApi.getDanDanmaku(id, 8);
      expect(urls.first.queryParameters['media_id'], '21087073');
      expect(urls.last.toString(), 'https://comment.bilibili.com/888.xml');
      expect(entries.map((e) => e.message), containsAll(['A & B', '测试']));
      expect(entries.length, 2);
      final top = entries.singleWhere((e) => e.type == 5);
      expect(top.source, contains('BiliBili'));
      expect(top.time, 5.6);
      expect(top.color.toARGB32(), 0xff0000ff);
    },
  );
  test(
    'Manual search accepts a local title, md or ss number and selects a CID',
    () async {
      for (final keyword in ['葬送的芙莉莲', 'Frieren', 'md21087073']) {
        final result = await DanmakuApi.searchAnimes(keyword);
        expect(result.animes.map((e) => e.animeId), contains(21087073));
      }
      final direct = (await DanmakuApi.searchAnimes('ss46089')).animes.single;
      expect(urls, isEmpty);
      final season = await DanmakuApi.getDanDanEpisodesByDanDanBangumiID(
        direct.animeId,
      );
      expect(season.episodes.map((e) => e.episodeId), [111, 888, 999]);
      final items = await DanmakuApi.getDanDanmakuByEpisodeID(
        season.episodes.first.episodeId,
      );
      expect(items.length, 2);
      expect(urls.last.path, '/111.xml');
    },
  );
  test(
    'Unknown titles or missing episodes never select an unrelated video',
    () async {
      expect(await DanmakuApi.getDanDanBangumiIDByBgmBangumiID(987654321), 0);
      expect(urls, isEmpty);
      expect(await DanmakuApi.getDanDanmaku(21087073, 2), isEmpty);
      expect(urls.any((u) => u.path.endsWith('.xml')), isFalse);
    },
  );
  test('Handles gzip and wrapped deflate, rejects error pages', () async {
    for (final packed in [gzip.encode(xml), zlib.encode(xml)]) {
      bytes = packed;
      expect((await DanmakuApi.getDanDanmakuByEpisodeID(111)).length, 2);
    }
    bytes = utf8.encode('<html>unavailable</html>');
    await expectLater(
      DanmakuApi.getDanDanmakuByEpisodeID(111),
      throwsA(anything),
    );
  });
}
