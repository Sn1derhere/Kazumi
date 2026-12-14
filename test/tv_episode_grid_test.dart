import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/pages/player/player_keyboard_shortcuts.dart';
import 'package:kazumi/pages/video/video_side_panel.dart';
import 'package:kazumi/pages/video/episode_selection_panel.dart';
import 'package:kazumi/pages/video/player_content_tabs.dart';
import 'package:kazumi/modules/roads/road_module.dart';

void main() {
  testWidgets('Actual episode grid navigation with confirm and focus return', (
    tester,
  ) async {
    final player = FocusNode();
    final panel = GlobalKey<VideoSidePanelState>();
    final grid = GlobalKey<EpisodeSelectionPanelState>();
    final tabs = TabController(length: 2, vsync: tester);
    addTearDown(player.dispose);
    addTearDown(tabs.dispose);
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => TvNavigation(child: child!),
        home: Scaffold(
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
                onOpened: () => WidgetsBinding.instance.addPostFrameCallback(
                  (_) => grid.currentState?.revealCurrentEpisode(),
                ),
                onClosed: player.requestFocus,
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
                            title: 'Show',
                            roads: [
                              Road(
                                name: '01',
                                data: List.generate(24, (i) => '$i'),
                                identifier: List.generate(24, (i) => 'EP $i'),
                              ),
                            ],
                            selectedRoad: 0,
                            selectedEpisode: 1,
                            downloads: const {},
                            onDownload: (_) {},
                            onEpisodeSelected: (int ep, int road) {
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
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(player.hasPrimaryFocus, isTrue);
    for (final key in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.select,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(chosen, isNotNull);
    expect(player.hasPrimaryFocus, isTrue);
  });
}
