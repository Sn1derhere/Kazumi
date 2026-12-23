// Test-only entrypoint. Build with -t tool/playback-lab/main.dart.
// The production app has no route to this harness.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:kazumi/app_widget.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/theme_provider.dart';
import 'package:kazumi/core_module.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/video/video_module.dart';
import 'package:kazumi/pages/video/video_page.dart';
import 'package:kazumi/pages/video/video_side_panel.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/services/platform/webview_feature_service.dart';
import 'package:kazumi/services/shaders/shader_asset_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

const _origin = 'http://127.0.0.1:18763';
const _source = 'Local test card';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await WebViewFeatureService.initialize();
  await Hive.initFlutter(
    '${(await getApplicationSupportDirectory()).path}/hive',
  );
  await GStorage.init();
  await MeteredNetworkService.refresh();

  // Metadata unrelated to playback stays offline. The plugin's search and
  // chapter requests, WebView and native video player all use real HTTP.
  for (final client in [DioFactory.apiDio, DioFactory.bangumiDio]) {
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, next) {
          // A real catalogue key with offline test metadata and comments.
          // No viewing data is sent to an external service by this test.
          final Object? fixture = switch (request.uri.path) {
            '/pgc/review/user' => {
              'code': 0,
              'result': {
                'media': {'season_id': 100},
              },
            },
            '/pgc/view/web/season' => {
              'code': 0,
              'result': {
                'episodes': [
                  {'title': '1', 'cid': 101},
                  {'title': '2', 'cid': 102},
                ],
              },
            },
            '/102.xml' => utf8.encode('<i/>'),
            '/acgDetail.php' => utf8.encode('<div class="seasonACG">'
                '<a href="//ani.gamer.com.tw/animeVideo.php?sn=35242">2</a></div>'),
            '/anime/v1/danmu.php' => {
              'data': {
                'danmu': [
                  for (int i = 0; i < 50; i++)
                    {'time': (2 * i + 1) * 10, 'text': 'TV TEST ${i+1}',
                      'color': '#FFFFFF', 'position': 0},
                ],
              },
            },
            '/101.xml' => utf8.encode(
              '<i><d p="1,1,25,16777215,0,0,0,1">TEST</d></i>',
            ),
            _ => null,
          };
          next.resolve(
            Response<Object>(
              requestOptions: request,
              statusCode: 200,
              data:
                  fixture ??
                  <String, dynamic>{
                    'bangumi': {'animeId': 0, 'episodes': []},
                    'errorCode': 0,
                    'success': true,
                    'errorMessage': '',
                    'data': [],
                    'total': 0,
                  },
            ),
          );
        },
      ),
    );
  }
  final module = createModule(
    register: (c) {
      c
        ..module(coreModule)
        ..route(
          '/',
          child: (_, _) => const _Lab(),
          transition: TransitionType.none,
        )
        ..module(videoModule);
    },
  );
  runApp(
    ModularApp(
      module: module,
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [KazumiDialog.observer, rootRouteObserver],
      defaultTransition: TransitionType.material,
      provide: (s) => s.addChangeNotifier<ThemeProvider>(ThemeProvider.new),
      child: const AppWidget(),
    ),
  );
}

class _Lab extends StatefulWidget {
  const _Lab();
  @override
  State<_Lab> createState() => _LabState();
}

class _LabState extends State<_Lab> {
  final _item = BangumiItem.fromJson({
    'id': 400602,
    'name': 'ColorCards',
    'images': <String, String>{},
    'rating': <String, dynamic>{},
  });
  late final InfoController _info = InfoController(inject<CollectController>())
    ..bangumiItem = _item;
  Timer? _monitor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    await inject<ShaderAssetService>().copyShadersToExternalDirectory();
    await inject<DownloadController>().init();
    final rules = inject<PluginsController>();
    await rules.init();
    rules.pluginList
      ..clear()
      ..add(
        Plugin.fromJson({
          'name': _source,
          'version': '1.0',
          'baseURL': '$_origin/',
          'searchURL': '$_origin/search?q=@keyword',
          'searchList': '//article[@class="result"]',
          'searchName': '//h2/a',
          'searchResult': '//h2/a',
          'chapterRoads': '//div[@class="road"]',
          'chapterResult': '//a',
        }),
      );
    if (!mounted) return;
    _monitor = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _sample(),
    );
    await _open();
  }

  Future<void> _open() => showAdaptiveBottomSheet<void>(
    context: context,
    maxHeightFactor: 0.88,
    builder: (_) => SourceSheet(infoController: _info),
  );

  // Read real public playback state from the active route without modifying
  // the production player, resolver, seek logic or history storage.
  void _sample() {
    final history = inject<HistoryController>().lastWatching(_item, _source);
    VideoPage? video;
    void visit(Element element) {
      if (video != null) return;
      final widget = element.widget;
      if (widget is VideoPage) {
        video = widget;
      } else {
        element.visitChildren(visit);
      }
    }

    rootNavigatorKey.currentContext?.visitChildElements(visit);
    final page = video;
    final player = page?.playerController;
    final playback = player?.playback;
    final focus = FocusManager.instance.primaryFocus?.context;
    final icon = focus?.findAncestorWidgetOfExactType<IconButton>();
    final label = focus?.findAncestorWidgetOfExactType<TextButton>()?.child;
    final data = <String, dynamic>{
      'button': icon?.tooltip ?? (label is Text ? label.data : null),
      'bar': player?.panel.showVideoController ?? false,
      'picker': focus?.findAncestorWidgetOfExactType<VideoSidePanel>() != null,
      'source': _info.pluginSearchResponseList.any((v) => v.data.isNotEmpty),
      'video': page != null,
      'history': history?.progress.inMilliseconds ?? 0,
      'historyEpisode': history?.episode ?? 0,
      'playing': playback?.playerPlaying ?? false,
      'position': playback?.playerPosition.inMilliseconds ?? 0,
      'duration': playback?.playerDuration.inMilliseconds ?? 0,
      'offset': playback?.startOffset ?? 0,
      'episode': page?.videoPageController.playbackEpisode.episode ?? 0,
      'url': player?.videoUrl ?? '',
      'comments': player?.danmaku.danDanmakus.length ?? 0,
      'danmaku': player?.danmaku.danmakuOn ?? false,
      'sr': playback?.superResolutionMode.name ?? '',
    };
    debugPrint('KZLAB ${jsonEncode(data)}');
  }

  @override
  void dispose() {
    _monitor?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: FilledButton(onPressed: _open, child: const Text(_source)),
    ),
  );
}
