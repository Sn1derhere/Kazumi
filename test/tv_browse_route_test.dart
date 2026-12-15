import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_module.dart';
import 'package:kazumi/pages/info/info_page.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/player/player_keyboard_shortcuts.dart';
import 'package:kazumi/pages/search/search_controller.dart';
import 'package:kazumi/pages/search/search_page.dart';
import 'package:kazumi/pages/video/episode_selection_panel.dart';
import 'package:kazumi/pages/video/player_content_tabs.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/video/video_side_panel.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/repositories/collect_crud_repository.dart';
import 'package:kazumi/repositories/collect_repository.dart';
import 'package:kazumi/repositories/search_history_repository.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/tv.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

// Only network responses and the video surface are simulated. Exercise the real
// search, detail, source, and episode widgets with their normal route handling.
class _SampleSearch extends SearchPageController {
  _SampleSearch() : super(CollectRepository(), SearchHistoryRepository());
  @override
  Future<void> searchBangumi(String input, {String type = 'add'}) async {
    if (type == 'add') return;
    isLoading = true;
    hasMoreSearchResults = false;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    bangumiList.clear();
    for (int i = 0; i < 16; i++) {
      bangumiList.add(
        BangumiItem(
          id: i + 1,
          type: 2,
          name: 'Series $i',
          nameCn: 'Test $i',
          summary: 'Summary',
          airDate: '2010-11-12',
          airWeekday: 3,
          rank: 22,
          images: {},
          tags: [],
          alias: [],
          ratingScore: 7.0,
          votes: 100,
          votesCount: List.filled(10, 10),
          info: 'Info',
        ),
      );
    }
    isLoading = false;
  }
}

class _SamplePlugin extends Fake implements Plugin {
  _SamplePlugin(this.name);
  @override
  String name;
  @override
  Future<PluginSearchResponse> queryBangumi(
    String keyword, {
    bool shouldRethrow = false,
    RuleCancelToken? cancelToken,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return PluginSearchResponse(
      pluginName: name,
      data: [
        SearchItem(name: 'Play $keyword', src: 'test'),
        SearchItem(name: 'Second $keyword', src: 'test2'),
      ],
    );
  }

  @override
  Future<List<Road>> queryChapterRoads(String source, {RuleCancelToken? cancelToken}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return [
      Road(
        name: 'Test road',
        data: List.generate(170, (i) => '$i'),
        identifier: List.generate(170, (i) => 'EP ${i + 1}'),
      ),
    ];
  }
}

void _expectFocus(WidgetTester tester, String text) {
  final label = find.text(text).hitTestable();
  expect(label, findsOneWidget, reason: '$text must be visible and unobstructed');
  final ring = tester.getRect(find.byKey(const ValueKey('tv-focus-ring')));
  expect(ring.contains(tester.getCenter(label)), isTrue, reason: '$text must have focus');
}

void main() {
  if (!isTvBuild) return;
  late Directory dir;
  late PathProviderPlatform previousProvider;
  setUpAll(() async {
    previousProvider = PathProviderPlatform.instance;
    dir = await Directory.systemTemp.createTemp('kazumi-tv-browse-');
    PathProviderPlatform.instance = _Paths(dir.path);
    Hive.init(dir.path);
    await GStorage.init();
  });
  tearDownAll(() async {
    try {
      await Hive.close();
    } finally {
      PathProviderPlatform.instance = previousProvider;
      await dir.delete(recursive: true);
    }
  });
  for (final mode in NavigationMode.values) {
    testWidgets('Search to an episode and back with D-pad in $mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      final compact = mode == NavigationMode.traditional;
      tester.view.physicalSize = compact ? const Size(640, 360) : const Size(1280, 720);
      addTearDown(tester.view.reset);
      final controller = _SampleSearch();
      final player = FocusNode(debugLabel: 'Player');
      final panel = GlobalKey<VideoSidePanelState>();
      final grid = GlobalKey<EpisodeSelectionPanelState>();
      final tabs = TabController(length: 2, vsync: tester);
      addTearDown(player.dispose);
      addTearDown(tabs.dispose);
      int? chosen;
      final plugins = PluginsController()
        ..pluginList.addAll([_SamplePlugin('Test A'), _SamplePlugin('Test B')]);
      final root = createModule(
        register: (c) {
          c
            ..addSingleton<ICollectCrudRepository>(CollectCrudRepository.new)
            ..addSingleton<CollectController>(CollectController.new)
            ..addSingleton<PluginsController>(() => plugins)
            ..module(infoModule)
            ..route('/', child: (_, _) => SearchPage(controller: controller))
            ..route(
              '/video/',
              child: (context, state) {
                final args = state.arguments as OnlineVideoPlaybackArgs;
                return Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      Focus(
                        focusNode: player,
                        autofocus: true,
                        child: PlayerKeyboardShortcuts(
                          tvMode: true,
                          focusScopeNode: player,
                          shortcuts: const {},
                          actions: {'episodes': () => panel.currentState!.toggle()},
                        ),
                      ),
                      VideoSidePanel(
                        key: panel,
                        fullscreen: false,
                        tvMode: true,
                        onClosed: player.requestFocus,
                        onOpened: () => WidgetsBinding.instance.addPostFrameCallback(
                          (_) => grid.currentState?.revealCurrentEpisode(),
                        ),
                        child: Column(
                          children: [
                            PlayerContentTabs(
                              controller: tabs,
                              onEpisodesSelected: () {},
                              onClose: () => panel.currentState!.close(),
                            ),
                            Expanded(
                              child: TabBarView(
                                controller: tabs,
                                children: [
                                  EpisodeSelectionPanel(
                                    key: grid,
                                    title: args.title,
                                    roads: args.roads,
                                    selectedRoad: 0,
                                    selectedEpisode: 47,
                                    downloads: const {},
                                    onDownload: (_) {},
                                    onEpisodeSelected: (ep, road) {
                                      chosen = ep;
                                      panel.currentState!.close();
                                    },
                                  ),
                                  const Placeholder(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
        },
      );
      await tester.pumpWidget(
        ModularApp(
          module: root,
          navigatorKey: rootNavigatorKey,
          navigatorObservers: [KazumiDialog.observer, rootRouteObserver],
          child: Builder(
            builder: (ctx) => MaterialApp.router(
              scaffoldMessengerKey: rootScaffoldMessengerKey,
              routerConfig: ModularApp.routerConfigOf(ctx),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(navigationMode: mode),
                child: TvNavigation(child: child!),
              ),
            ),
          ),
        ),
      );
      // Allow asynchronous source requests, transitions and lazy slivers to
      // finish even when the input cursor or a loading indicator is animating.
      Future<void> settle() async {
        for (int i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      Future<void> send(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await settle();
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await settle();
      }

      const ok = LogicalKeyboardKey.select,
          down = LogicalKeyboardKey.arrowDown,
          right = LogicalKeyboardKey.arrowRight,
          up = LogicalKeyboardKey.arrowUp;
      await settle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('Series');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle();
      expect(primaryFocus?.debugLabel, 'First search result');
      await send(right);
      await send(ok);
      expect(find.byType(InfoPage), findsOneWidget);
      _expectFocus(tester, '开始观看');
      await send(ok);
      expect(find.byType(SourceSheet), findsOneWidget);
      await send(down);
      _expectFocus(tester, 'Play Test 1');
      await send(ok);
      expect(player.hasPrimaryFocus, isTrue);
      await send(up);
      expect(find.byType(EpisodeSelectionPanel), findsOneWidget);
      _expectFocus(tester, 'EP 47');
      // These rows were reachable behind the opaque range strip on resume.
      final columns = compact ? 3 : 4;
      final moves = compact ? 2 : 8;
      for (var i = 1; i <= moves; i++) {
        await send(up);
        _expectFocus(tester, 'EP ${47 - i * columns}');
      }
      for (var i = 0; i < moves; i++) {
        await send(down);
      }
      await send(right);
      _expectFocus(tester, 'EP 48');
      await send(ok);
      expect(chosen, 48);
      expect(player.hasPrimaryFocus, isTrue);
      await back();
      expect(find.byType(SourceSheet), findsOneWidget);
      _expectFocus(tester, 'Play Test 1');
      await back();
      expect(find.byType(InfoPage), findsOneWidget);
      _expectFocus(tester, '开始观看');
      await back();
      expect(find.byType(SearchPage), findsOneWidget);
      _expectFocus(tester, 'Test 1');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
