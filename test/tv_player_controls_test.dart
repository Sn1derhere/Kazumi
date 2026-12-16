import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/pages/player/player_keyboard_shortcuts.dart';
import 'package:kazumi/pages/player/tv_player_controls.dart';
import 'package:kazumi/pages/video/video_side_panel.dart';

void main() {
  testWidgets('TV remote handles OK, seeking and media keys only on the video',
      (tester) async {
    final player = FocusNode();
    final button = FocusNode();
    addTearDown(player.dispose);
    addTearDown(button.dispose);
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Focus(
          focusNode: player,
          autofocus: true,
          child: Column(children: [
            PlayerKeyboardShortcuts(
              tvMode: true,
              focusScopeNode: player,
              shortcuts: const {},
              actions: {
                for (final action in ['playorpause', 'rewind', 'forward', 'next'])
                  action: () => events.add(action),
              },
              longPressActions: {
                'forward': PlayerLongPressShortcutActions(
                  onRepeat: () => events.add('speed'),
                  onRelease: () => events.add('release'),
                ),
              },
            ),
            TextButton(
              focusNode: button,
              onPressed: () => events.add('button'),
              child: const Text('Button'),
            ),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select,
        physicalKey: PhysicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select,
        physicalKey: PhysicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select,
        physicalKey: PhysicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext,
        physicalKey: PhysicalKeyboardKey.mediaTrackNext);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    button.requestFocus();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(events, [
      'playorpause', 'rewind', 'next', 'forward', 'speed', 'release', 'button',
    ]);
  });

  testWidgets('Up focuses episodes and Back returns to the player',
      (tester) async {
    final player = FocusNode();
    final episode = FocusNode();
    final panel = GlobalKey<VideoSidePanelState>();
    addTearDown(player.dispose);
    addTearDown(episode.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(fit: StackFit.expand, children: [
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
            child: TextButton(
              focusNode: episode,
              autofocus: true,
              onPressed: () {},
              child: const Text('Episode'),
            ),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(player.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(episode.hasPrimaryFocus, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Episode'), findsNothing);
    expect(player.hasPrimaryFocus, isTrue);
  });

  testWidgets('Down opens a navigable quick menu without seeking',
      (tester) async {
    final player = FocusNode();
    addTearDown(player.dispose);
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Focus(
          focusNode: player,
          autofocus: true,
          child: Builder(builder: (context) {
            return PlayerKeyboardShortcuts(
              tvMode: true,
              focusScopeNode: player,
              shortcuts: const {},
              actions: {
                'forward': () => events.add('forward'),
                'controls': () async {
                  final action = await showAdaptiveBottomSheet<String>(
                    context: context,
                    enableDrag: false,
                    builder: (_) => const TvPlayerControls(
                      playing: true,
                      danmakuOn: true,
                      speed: 1,
                      skipSeconds: 80,
                      hasEpisodePanel: true,
                    ),
                  );
                  if (action != null) events.add(action);
                },
              },
            );
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('暂停'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(events, ['next']);
    expect(player.hasPrimaryFocus, isTrue);
    // Traverse the bottom row with the D-pad. The player must never treat
    // these moves as seeks or episode changes while the dialog is open.
    for (final target in ['speedup', 'speed1', 'speeddown']) {
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        if (target == 'speedup') LogicalKeyboardKey.arrowRight,
        if (target == 'speeddown') LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.select,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(events.last, target);
      expect(player.hasPrimaryFocus, isTrue);
    }
    expect(events, ['next', 'speedup', 'speed1', 'speeddown']);
    for (final (action, moves) in [
      ('superResolution', [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowLeft]),
      ('danmakuSource', List.filled(3, LogicalKeyboardKey.arrowDown)),
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.text('超分辨率'), findsOneWidget);
      expect(find.text('弹幕选源'), findsOneWidget);
      for (final key in [...moves, LogicalKeyboardKey.select]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(events.last, action);
      expect(player.hasPrimaryFocus,isTrue);
    }
  });
}
