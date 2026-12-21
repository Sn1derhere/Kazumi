import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/pages/player/player_keyboard_shortcuts.dart';
import 'package:kazumi/pages/player/tv_player_bars.dart';

void main() {
  const up = LogicalKeyboardKey.arrowUp,
      down = LogicalKeyboardKey.arrowDown,
      left = LogicalKeyboardKey.arrowLeft,
      right = LogicalKeyboardKey.arrowRight,
      ok = LogicalKeyboardKey.enter;
  late FocusNode video;
  late TvPlayerBars bars;
  late List<String> actions;
  late ValueNotifier<bool> visible;

  Future<void> mount(WidgetTester tester) async {
    video = FocusNode();
    visible = ValueNotifier(false);
    actions = [];
    bars = TvPlayerBars(
      player: video,
      show: () => visible.value = true,
      hide: () => visible.value = false,
    );
    addTearDown(video.dispose);
    addTearDown(bars.dispose);
    addTearDown(visible.dispose);
    Widget button(String label, [FocusNode? node]) => TextButton(
      focusNode: node,
      onPressed: () => actions.add(label),
      child: Text(label),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => TvNavigation(child: child!),
        home: Scaffold(
          body: Focus(
            focusNode: video,
            autofocus: true,
            child: Column(
              children: [
                PlayerKeyboardShortcuts(
                  tvMode: true,
                  focusScopeNode: video,
                  tvBars: bars,
                  shortcuts: const {},
                  actions: {
                    for (final name in [
                      'episodes',
                      'controls',
                      'playorpause',
                      'forward',
                      'rewind',
                    ])
                      name: () => actions.add(name),
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: visible,
                  builder: (_, shown, _) => !shown
                      ? const SizedBox.shrink()
                      : Column(
                          children: [
                            bars.row(
                              top: true,
                              child: Row(
                                children: [
                                  button('back'),
                                  button('skip', bars.skip),
                                  button('pip'),
                                  KazumiMenuButton(
                                    builder: (_, toggle) => TextButton(
                                      onPressed: toggle,
                                      child: const Text('more'),
                                    ),
                                    menuChildren: [
                                      KazumiMenuItem(
                                        label: 'one',
                                        onPressed: () => actions.add('one'),
                                      ),
                                      KazumiMenuItem(
                                        label: 'two',
                                        onPressed: () => actions.add('two'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            bars.row(
                              top: false,
                              child: Row(
                                children: [
                                  button('play'),
                                  button('next'),
                                  button('comments', bars.danmaku),
                                  const Spacer(),
                                  button('resolution'),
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
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pump();
    await t.pump();
  }

  testWidgets(
    'Single presses reach real buttons, row edges do not seek, Back restores playback shortcuts',
    (t) async {
      await mount(t);
      for (final k in [down, ok, right, right, ok, up, left, ok, right, ok]) {
        await press(t, k);
      }
      expect(actions, ['comments', 'resolution', 'back', 'skip']);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(video.hasPrimaryFocus, isTrue);
      expect(visible.value, isFalse);
      await press(t, right);
      await press(t, ok);
      expect(actions.last, 'playorpause');
      expect(actions, contains('forward'));
    },
  );

  testWidgets(
    'Double press works before the first frame and after a row change',
    (t) async {
      await mount(t);
      await t.sendKeyEvent(down);
      await t.sendKeyEvent(down);
      await t.pumpAndSettle();
      expect(actions, ['controls']);
      expect(video.hasPrimaryFocus, isTrue);
      await press(t, down);
      await press(t, up);
      await t.pump(const Duration(milliseconds: 250));
      await press(t, up);
      expect(actions, ['controls', 'episodes']);
      expect(video.hasPrimaryFocus, isTrue);
    },
  );

  testWidgets(
    'Long press, slow presses and intervening keys never open shortcuts',
    (t) async {
      await mount(t);
      await t.sendKeyDownEvent(down);
      await t.pumpAndSettle();
      await t.sendKeyRepeatEvent(down);
      await t.sendKeyUpEvent(down);
      await t.pump(const Duration(milliseconds: 650));
      for (final k in [down, left, down, ok, down, LogicalKeyboardKey.escape]) {
        await press(t, k);
      }
      expect(actions, ['next']);
      expect(video.hasPrimaryFocus, isTrue);
    },
  );

  testWidgets('More menu receives focus and Back closes only the menu', (
    t,
  ) async {
    await mount(t);
    for (final k in [up, right, right, ok]) {
      await press(t, k);
    }
    await t.pumpAndSettle();
    expect(find.text('one'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('one'), findsNothing);
    expect(visible.value, isTrue);
    for (final k in [ok, down, ok]) {
      await press(t, k);
      await t.pumpAndSettle();
    }
    expect(actions, ['two']);
  });
}
