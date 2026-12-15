import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/widget/tv_navigation.dart';
import 'package:kazumi/modules/plugin/plugin_http_module.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/my/my_controller.dart';
import 'package:kazumi/pages/onboarding/onboarding_page.dart';
import 'package:kazumi/pages/onboarding/steps/disclaimer_step.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/tv.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _MyController extends Fake implements MyController {}

void main() {
  if (!isTvBuild) return;
  late Directory dir;
  late PathProviderPlatform previous;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('kazumi_tv_onboarding_');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    Hive.init(dir.path);
    await GStorage.init();
  });
  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = previous;
    await dir.delete(recursive: true);
  });

  for (final mode in NavigationMode.values) {
    testWidgets('Read terms, install a rule and return to Start with $mode', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 540);
      addTearDown(tester.view.reset);
      final plugins = PluginsController(
        catalogLoader: (_) async => List.generate(
          20,
          (i) => PluginHTTPItem(
            name: 'Sample $i',
            version: '1.0',
            useNativePlayer: true,
            author: 'Fixture',
            lastUpdate: 100 - i,
          ),
        ),
        pluginLoader: (_, name) async =>
            Plugin.fromJson({'name': name, 'version': '1.0'}),
        pluginJsonWriter: (_) async {},
      );
      const path = 'assets/statements/statements.txt';
      final text = await tester.runAsync(() => File(path).readAsBytes());
      rootBundle.evict(path);
      tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'flutter/assets',
        (data) async {
          if (data == null || utf8.decode(data.buffer.asUint8List()) != path) {
            return null;
          }
          return ByteData.sublistView(text!);
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavigatorKey,
          scaffoldMessengerKey: rootScaffoldMessengerKey,
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(navigationMode: mode),
            child: TvNavigation(child: child!),
          ),
          home: OnboardingPage(
            pluginsController: plugins,
            myController: _MyController(),
          ),
        ),
      );
      // A loading indicator can loop until the async asset read finishes.
      Future<void> settle() async {
        for (var i = 0; i < 12; ++i) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      Future<void> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await settle();
      }

      await settle();
      expect(primaryFocus?.debugLabel, 'Continue onboarding');
      final terms = tester
          .widget<DisclaimerStep>(find.byType(DisclaimerStep))
          .controller!;
      expect(terms.position.maxScrollExtent, greaterThan(0));
      expect(terms.offset, 0);
      await key(LogicalKeyboardKey.arrowDown);
      expect(terms.offset, greaterThan(0));
      await key(LogicalKeyboardKey.arrowUp);
      expect(terms.offset, 0);
      await key(LogicalKeyboardKey.select);
      expect(find.text('继续'), findsOneWidget);
      await key(LogicalKeyboardKey.arrowUp);
      expect(primaryFocus?.debugLabel, isNot('Continue onboarding'));
      await key(LogicalKeyboardKey.arrowRight);
      expect(primaryFocus?.debugLabel, 'Continue onboarding');
      await key(LogicalKeyboardKey.select);
      expect(find.text('开始使用'), findsOneWidget);
      await key(LogicalKeyboardKey.arrowUp);
      await key(LogicalKeyboardKey.arrowDown);
      await key(LogicalKeyboardKey.select);
      expect(plugins.pluginList.single.name, 'Sample 0');
      await key(LogicalKeyboardKey.arrowRight);
      expect(primaryFocus?.debugLabel, 'Continue onboarding');
      await tester.binding.handlePopRoute();
      await settle();
      expect(find.text('继续'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    });
  }
}
