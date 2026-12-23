import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/player/controller/player_danmaku_controller.dart';
import 'package:kazumi/pages/player/danmaku_source_sheet.dart';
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

class _Selection extends Fake implements PlayerDanmakuController {
  int? cid;
  bool enabled = false;
  @override
  Future<bool> getDanDanmakuByEpisodeID(int episodeID) async {
    cid = episodeID;
    return true;
  }

  @override
  void setDanmakuEnabled(bool value) => enabled = value;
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
    await Hive.openBox<dynamic>('setting', bytes: Uint8List(0));
    await GStorage.init();
    DioFactory.apiDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, next) {
          urls.add(request.uri);
          final Object data = switch (request.uri.path) {
            '/acgDetail.php' => utf8.encode(
              '<div class="seasonACG"><a href="//ani.gamer.com.tw/animeVideo.php?sn=35241">1</a><a href="//ani.gamer.com.tw/animeVideo.php?sn=9">更多</a></div>',
            ),
            '/anime/v1/video.php' => {
              'data': {
                'anime': {
                  'acgSn': 127137,
                  'episodeIndex': 0,
                  'episodes': {
                    '0': [
                      {'episode': 1, 'videoSn': 35241},
                      {'episode': 17, 'videoSn': 35999},
                    ],
                    '3': [
                      {'episode': 17, 'videoSn': 42},
                    ],
                  },
                },
              },
            },
            '/anime/v1/danmu.php' => {
              'data': {
                'danmu': [
                  {
                    'time': 35,
                    'text': '测试弹幕',
                    'position': 1,
                    'color': '#112233',
                  },
                  {'time': -1, 'text': 'bad'},
                  {'time': 10, 'text': ' '},
                ],
              },
            },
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
      expect(id, 400602);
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
      expect(await DanmakuApi.getDanDanmaku(400602, 2), isEmpty);
      expect(urls.any((u) => u.path.endsWith('.xml')), isFalse);
      expect(urls.any((u) => u.path.endsWith('/danmu.php')), isFalse);
    },
  );
  test(
    'Empty or broken Bili response falls back to the same Gamer episode',
    () async {
      for (final body in ['<i/>', '<html>error</html>']) {
        bytes = utf8.encode(body);
        final item = (await DanmakuApi.getDanDanmaku(400602, 1)).single;
        expect(item.source, contains('Gamer'));
        expect(item.type, 5);
        expect(item.color.toARGB32(), 0xff112233);
        expect(item.time, 3.5);
        expect(urls.last.queryParameters['videoSn'], '35241');
      }
      final later = await DanmakuApi.getDanDanmaku(400602, 17);
      expect(later.single.source, contains('Gamer'));
      expect(urls.last.queryParameters['videoSn'], '35999');
    },
  );
  test('Source switches limit both automatic and manual requests', () async {
    addTearDown(() async {
      await GStorage.putSetting(SettingsKeys.danmakuBiliBiliSource, true);
      await GStorage.putSetting(SettingsKeys.danmakuGamerSource, true);
    });
    await GStorage.putSetting(SettingsKeys.danmakuBiliBiliSource, false);
    expect(await DanmakuApi.getDanDanBangumiIDByBgmBangumiID(321885), 321885);
    expect(
      (await DanmakuApi.getDanDanmaku(321885, 1)).single.source,
      contains('Gamer'),
    );
    expect(urls.first.queryParameters['s'], '110764');
    final result = (await DanmakuApi.searchAnimes(
      'Frieren',
    )).animes.firstWhere((a) => a.typeDescription.contains('127137'));
    final ep = (await DanmakuApi.getDanDanEpisodesByDanDanBangumiID(
      result.animeId,
    )).episodes.first;
    expect(
      (await DanmakuApi.getDanDanmakuByEpisodeID(ep.episodeId)).single.source,
      contains('Gamer'),
    );
    expect(urls.every((u) => u.host.endsWith('.gamer.com.tw')), isTrue);
    expect((await DanmakuApi.searchAnimes('ss46089')).animes, isEmpty);
    await GStorage.putSetting(SettingsKeys.danmakuGamerSource, false);
    urls.clear();
    expect(await DanmakuApi.getDanDanmaku(400602, 1), isEmpty);
    expect(urls, isEmpty);
  });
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
  for (final height in [360.0, 540.0]) {
    testWidgets(
      'Remote OK opens a result and selects its episode at height $height',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(height * 16 / 9, height);
        addTearDown(tester.view.reset);
        final selection = _Selection();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: rootNavigatorKey,
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(
                ctx,
              ).copyWith(navigationMode: NavigationMode.directional),
              child: TvNavigation(child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  autofocus: true,
                  onPressed: () => showDanmakuSourceSheet(
                    ctx,
                    bangumiId: 400602,
                    initialKeyword: 'ss46089',
                    danmakuController: selection,
                    onBeforeApply: () {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        Future<void> settle() async {
          for (int i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
        }

        Future<void> select(String text) async {
          final label = find.text(text).hitTestable();
          expect(label, findsOneWidget);
          for (
            int i = 0;
            i < 4 && !primaryFocus!.rect.contains(tester.getCenter(label));
            i++
          ) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await settle();
          }
          expect(
            primaryFocus!.rect.contains(tester.getCenter(label)),
            isTrue,
            reason: text,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await settle();
        }

        await settle();
        await select('Open');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle();
        await select('BiliBili · ss46089');
        await select('第 1 集 第一话');
        expect(selection.cid, 111);
        expect(selection.enabled, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await settle();
      },
    );
  }
}
