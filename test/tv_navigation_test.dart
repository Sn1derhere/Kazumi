import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/menu/menu.dart';

import 'package:kazumi/utils/tv.dart';

void main() {
  if (!isTvBuild) return;
  testWidgets('TV outline leaves the focused content fully visible', (
    tester,
  ) async {
    final boundary = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: boundary,
          child: const TvNavigation(
            child: Center(
              child: Focus(
                autofocus: true,
                child: ColoredBox(
                  color: Color(0xFFFFFFFF),
                  child: SizedBox(width: 96, height: 48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsOneWidget);
    final surface =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final center = await tester.runAsync(() async {
      final frame = await surface.toImage();
      final pixels = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
      final index = (frame.height ~/ 2 * frame.width + frame.width ~/ 2) * 4;
      frame.dispose();
      return pixels!.getUint32(index);
    });
    expect(center, 0xFFFFFFFF);
  });
  testWidgets('rail to nested tab and back', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.reset);
    final f1 = FocusNode(debugLabel: 'A'), f2 = FocusNode(debugLabel: 'B');
    final f3 = FocusNode(debugLabel: 'C');
    final module = createModule(
      register: (c) {
        c.route(
          '/tab',
          child: (context, state) => ScaffoldMenu(location: state.uri.path),
          children: (sub) {
            sub.route(
              '/popular/',
              child: (context, state) => Scaffold(
                body: Row(
                  children: [
                    KazumiMenuButton(
                      menuChildren: [
                        KazumiMenuItem(label: 'Filter', onPressed: () {}),
                      ],
                      builder: (_, toggle) => TextButton(
                        focusNode: f1,
                        onPressed: toggle,
                        child: const Text('A'),
                      ),
                    ),
                    TextButton(
                      focusNode: f2,
                      onPressed: () {},
                      child: const Text('B'),
                    ),
                  ],
                ),
              ),
            );
            sub.route(
              '/timeline/',
              child: (context, state) => Scaffold(
                body: TextButton(
                  focusNode: f3,
                  onPressed: () {},
                  child: const Text('C'),
                ),
              ),
            );
          },
        );
      },
    );
    await tester.pumpWidget(
      ModularApp(
        module: module,
        initialRoute: '/tab/popular/',
        child: Builder(
          builder: (context) => MaterialApp.router(
            builder: (context, child) => TvNavigation(child: child!),
            routerConfig: ModularApp.routerConfigOf(context),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A'), findsOneWidget);
    expect(f1.hasPrimaryFocus, isTrue);
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsOneWidget);
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    expect(f2.hasPrimaryFocus, isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(f1.hasPrimaryFocus, isTrue);
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsOneWidget);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(f1.hasPrimaryFocus, isFalse);
    expect(
      primaryFocus!.context!
          .findAncestorWidgetOfExactType<FloatingActionButton>()
          ?.tooltip,
      '搜索',
    );
    expect(
      primaryFocus!.context!.findAncestorWidgetOfExactType<NavigationRail>(),
      isNotNull,
    );
    await press(LogicalKeyboardKey.arrowRight);
    expect(f1.hasPrimaryFocus, isTrue);
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsOneWidget);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    expect(find.text('C'), findsOneWidget);

    expect(f3.hasPrimaryFocus, isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(
      primaryFocus!.context!.findAncestorWidgetOfExactType<NavigationRail>(),
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    f1.dispose();
    f2.dispose();
    f3.dispose();
  });
}
