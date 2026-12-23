import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/settings/settings_module.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/settings/settings_dropdown_tile.dart';
import 'package:kazumi/bean/settings/network_mirror_settings.dart';
import 'package:kazumi/services/network/rules_mirror.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/pages/settings/super_resolution_settings.dart';
import 'package:kazumi/pages/settings/renderer_settings.dart';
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
  late Directory dir;
  late PathProviderPlatform previous;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('kazumi_tv_settings_');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    Hive.init(dir.path);
    await Hive.openBox<dynamic>('setting', bytes: Uint8List(0));
    await GStorage.init();
  });
  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = previous;
    await dir.delete(recursive: true);
  });

  for (final mode in NavigationMode.values) {
    Future<void> mount(WidgetTester tester, Widget child) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(680, 400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: mode),
            child: TvNavigation(child: child!),
          ),
          home: SettingsPaneScope(
            embedded: true,
            showBackButton: true,
            onBack: () {},
            child: child,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    const down = LogicalKeyboardKey.arrowDown,
        up = LogicalKeyboardKey.arrowUp,
        ok = LogicalKeyboardKey.select;
    void focused(WidgetTester tester, String label) {
      final text = find.text(label).hitTestable();
      expect(text, findsOneWidget, reason: label);
      final rect = tester.getRect(find.byKey(const ValueKey('tv-focus-ring')));
      expect(
        rect.contains(tester.getCenter(text)),
        isTrue,
        reason: 'Expected focus on $label, found $rect',
      );
    }

    testWidgets('Enter super-resolution from player settings in $mode', (
      tester,
    ) async {
      final saved = mode == NavigationMode.traditional ? 1 : 3;
      await GStorage.putSetting<int>(
        SettingsKeys.defaultSuperResolutionMode,
        saved,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 540);
      addTearDown(tester.view.reset);
      final module = createModule(register: (c) => c.module(settingsModule));
      await tester.pumpWidget(
        ModularApp(
          module: module,
          initialRoute: '/settings/player',
          child: Builder(
            builder: (ctx) => MaterialApp.router(
              routerConfig: ModularApp.routerConfigOf(ctx),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(navigationMode: mode),
                child: TvNavigation(child: child!),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool onLabel(String value) {
        final label = find.text(value).hitTestable();
        return label.evaluate().length == 1 &&
            primaryFocus!.rect.contains(tester.getCenter(label));
      }

      for (int i = 0; i < 8 && !onLabel('超分辨率'); i++) {
        await key(tester, down);
      }
      focused(tester, '超分辨率');
      await key(tester, ok);
      expect(find.byType(SuperResolutionSettings), findsOneWidget);
      focused(tester, saved == 1 ? '关闭' : '质量档');
      await key(tester, saved == 1 ? down : up);
      if (saved == 1) {
        focused(tester, '仅锐化');
        await key(tester, down);
      }
      focused(tester, '效率档');
      await key(tester, ok);
      expect(GStorage.getSetting(SettingsKeys.defaultSuperResolutionMode), 2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      focused(tester, '超分辨率');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
    testWidgets('D-pad can visit every super-resolution setting in $mode', (
      tester,
    ) async {
      await tester.runAsync(
        () => GStorage.putSetting<int>(
          SettingsKeys.defaultSuperResolutionMode,
          1,
        ),
      );
      await mount(tester, const SuperResolutionSettings());
      focused(tester, '关闭');
      await key(tester, down);
      focused(tester, '仅锐化');
      await key(tester, down);
      focused(tester, '效率档');
      expect(GStorage.getSetting(SettingsKeys.defaultSuperResolutionMode), 1);
      await key(tester, ok);
      expect(GStorage.getSetting(SettingsKeys.defaultSuperResolutionMode), 2);
      await key(tester, down);
      focused(tester, '质量档');
      await key(tester, ok);
      expect(GStorage.getSetting(SettingsKeys.defaultSuperResolutionMode), 3);
      await key(tester, down);
      focused(tester, '片段着色器');
      await key(tester, down);
      focused(tester, '计算着色器');
      await key(tester, up);
      await key(tester, up);
      focused(tester, '质量档');
    });
    testWidgets('Renderer list only commits on OK in $mode', (tester) async {
      await tester.runAsync(
        () => GStorage.putSetting(SettingsKeys.androidVideoRenderer, 'auto'),
      );
      await mount(tester, const RendererSettings());
      focused(tester, 'auto');
      await key(tester, down);
      focused(tester, 'gpu');
      expect(GStorage.getSetting(SettingsKeys.androidVideoRenderer), 'auto');
      await key(tester, ok);
      expect(GStorage.getSetting(SettingsKeys.androidVideoRenderer), 'gpu');
    });
    testWidgets(
      'Network picker keeps selection until OK, Back cancels in $mode',
      (tester) async {
        await GStorage.putSetting(
          SettingsKeys.rulesMirror,
          RulesMirror.ghProxy.name,
        );
        await mount(
          tester,
          Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                autofocus: true,
                onPressed: () => selectAccelerationMode(
                  ctx,
                  title: '测试',
                  current: RulesMirror.current,
                  modes: RulesMirror.values,
                  setting: SettingsKeys.rulesMirror,
                ),
                child: const Text('打开网络选项'),
              ),
            ),
          ),
        );
        await key(tester, ok);
        await key(tester, down);
        focused(tester, 'ghfast');
        expect(RulesMirror.current, RulesMirror.ghProxy);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(RulesMirror.current, RulesMirror.ghProxy);
        focused(tester, '打开网络选项');
      },
    );
    testWidgets('Select a secondary menu entry with the D-pad in $mode', (
      tester,
    ) async {
      int selected = 1;
      await mount(
        tester,
        Scaffold(
          body: Center(
            child: SizedBox(
              height: 64,
              child: SettingsDropdownTile<int>(
                title: const Text('Select option'),
                value: 1,
                options: const {1: 'One', 2: 'Two', 3: 'Three'},
                onChanged: (v) => selected = v,
              ),
            ),
          ),
        ),
      );
      await key(tester, ok);
      await key(tester, down);
      focused(tester, 'Two');
      expect(selected, 1);
      await key(tester, ok);
      expect(selected, 2);
    });
  }
}
