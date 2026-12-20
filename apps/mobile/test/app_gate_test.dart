import 'dart:async';

import 'package:azin_forex/core/config/app_config.dart';
import 'package:azin_forex/core/config/app_gate.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/app_gate/app_gate_pages.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const released = AppVersionConfig(androidVersion: '1.0.3', iosVersion: '1.0.2');

AppMode modeOf(String version, {String platform = 'android', AppVersionConfig? config = released}) =>
    resolveAppMode(config: config, platform: platform, version: version);

/// An AppConfig whose server answers [json], or fails when it is null.
AppConfig configWith(Map<String, dynamic>? json, {String version = '1.0.3', String platform = 'android'}) => AppConfig(
  fetch: () async => json ?? (throw Exception('offline')),
  readVersion: () async => version,
  platform: platform,
);

Future<void> pumpGate(WidgetTester tester, Widget page, {Locale locale = const Locale('en')}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.allDelegates,
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('compareVersions', () {
    test('compares part by part as numbers', () {
      expect(compareVersions('1.0.10', '1.0.9'), 1);
      expect(compareVersions('1.0.2', '1.0.3'), -1);
      expect(compareVersions('2.0', '1.9.9'), 1);
    });

    test('ignores the build number and missing parts', () {
      expect(compareVersions('1.0.3+7', '1.0.3'), 0);
      expect(compareVersions('1.0', '1.0.0'), 0);
    });
  });

  group('resolveAppMode', () {
    test('the released version gets full trading, any other prices only', () {
      expect(modeOf('1.0.3'), AppMode.full);
      expect(modeOf('1.0.2'), AppMode.demo); // older
      expect(modeOf('1.0.4'), AppMode.demo); // newer, in store review
    });

    test('iPhone is checked against its own version; the web preview follows Android', () {
      expect(modeOf('1.0.2', platform: 'ios'), AppMode.full);
      expect(modeOf('1.0.3', platform: 'ios'), AppMode.demo);
      expect(modeOf('1.0.3', platform: 'web'), AppMode.full);
    });

    test('force update stops older versions only', () {
      const forced = AppVersionConfig(androidVersion: '1.0.3', forceUpdate: true);
      expect(modeOf('1.0.2', config: forced), AppMode.updateRequired);
      expect(modeOf('1.0.3', config: forced), AppMode.full);
      expect(modeOf('1.0.4', config: forced), AppMode.demo);
    });

    test('maintenance comes before everything', () {
      const closed = AppVersionConfig(androidVersion: '1.0.3', forceUpdate: true, maintenance: true);
      expect(modeOf('1.0.2', config: closed), AppMode.maintenance);
      expect(modeOf('1.0.3', config: closed), AppMode.maintenance);
    });

    test('no version set means full trading for everyone', () {
      expect(modeOf('0.9', config: const AppVersionConfig()), AppMode.full);
    });

    test('with no settings at all it shows prices only', () {
      expect(modeOf('1.0.3', config: null), AppMode.demo);
    });

    test('an update is "available" only when this version is older', () {
      expect(isUpdateAvailable(config: released, platform: 'android', version: '1.0.2'), isTrue);
      expect(isUpdateAvailable(config: released, platform: 'android', version: '1.0.3'), isFalse);
      expect(isUpdateAvailable(config: released, platform: 'android', version: '1.0.4'), isFalse);
    });
  });

  group('AppConfig', () {
    test('reads the server settings and remembers them for offline starts', () async {
      final online = configWith({'androidVersion': '1.0.3', 'forceUpdate': true, 'maintenance': false});
      await online.load();
      expect(online.isLoaded, isTrue);
      expect(online.mode, AppMode.full);
      expect(online.version, '1.0.3');
      await pumpEventQueue();

      // Next start, offline: the saved copy still says 1.0.3 is released.
      final offline = configWith(null, version: '1.0.2');
      await offline.load();
      expect(offline.mode, AppMode.updateRequired);
      offline.dispose();
      online.dispose();
    });

    testWidgets('offline with nothing saved shows prices only, then retries', (tester) async {
      var online = false;
      final config = AppConfig(
        fetch: () async => online ? <String, dynamic>{'androidVersion': '1.0.3'} : throw Exception('offline'),
        readVersion: () async => '1.0.3',
        platform: 'android',
      );
      unawaited(config.load());
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(config.isLoaded, isTrue);
      expect(config.mode, AppMode.demo);

      online = true;
      await tester.pump(AppConfig.retryDelay + const Duration(seconds: 1));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(config.mode, AppMode.full);
      config.dispose();
    });

    testWidgets('with saved settings the app opens at once, even if the server hangs', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'app_config_cache': '{"androidVersion":"1.0.3","maintenance":true}'});
      final hang = Completer<Map<String, dynamic>>();
      final config = AppConfig(fetch: () => hang.future, readVersion: () async => '1.0.3', platform: 'android');
      unawaited(config.load());
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(config.isLoaded, isTrue);
      expect(config.mode, AppMode.maintenance);

      // The server's answer replaces the saved copy.
      hang.complete({'androidVersion': '1.0.3'});
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(config.mode, AppMode.full);
      config.dispose();
    });

    testWidgets('with nothing saved it waits at most 5 seconds, then shows prices only', (tester) async {
      final hang = Completer<Map<String, dynamic>>();
      final config = AppConfig(fetch: () => hang.future, readVersion: () async => '1.0.3', platform: 'android');
      unawaited(config.load());
      await tester.pump(const Duration(seconds: 4));
      expect(config.isLoaded, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(config.isLoaded, isTrue);
      expect(config.mode, AppMode.demo);

      hang.complete({'androidVersion': '1.0.3'});
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(config.mode, AppMode.full);
      config.dispose();
    });

    test('keeps the last settings when a refresh fails', () async {
      var online = true;
      final config = AppConfig(
        fetch: () async => online ? {'androidVersion': '1.0.3', 'maintenance': true} : throw Exception('offline'),
        readVersion: () async => '1.0.3',
        platform: 'android',
      );
      await config.load();
      expect(config.mode, AppMode.maintenance);
      online = false;
      await config.refresh();
      expect(config.mode, AppMode.maintenance);
      config.dispose();
    });

    test('maintenance message: the admin text in this language, else English', () async {
      final config = configWith({'maintenance': true, 'maintenanceMessageEn': 'Back at 6', 'maintenanceMessageAr': ''});
      await config.load();
      expect(config.maintenanceMessage('en'), 'Back at 6');
      expect(config.maintenanceMessage('ar'), 'Back at 6');
      config.dispose();
    });
  });

  group('screens', () {
    testWidgets('maintenance shows the admin message and checks again', (tester) async {
      var calls = 0;
      final config = AppConfig(
        fetch: () async {
          calls++;
          return {'maintenance': true, 'maintenanceMessageAr': 'نعود الساعة 6'};
        },
        readVersion: () async => '1.0.3',
        platform: 'android',
      );
      await tester.runAsync(config.load);
      await pumpGate(tester, MaintenancePage(config: config), locale: const Locale('ar'));
      expect(find.text('التطبيق قيد الصيانة'), findsOneWidget);
      expect(find.text('نعود الساعة 6'), findsOneWidget);

      await tester.tap(find.text('حاول مرة أخرى'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(calls, 2);
      config.dispose();
    });

    testWidgets('maintenance without a message uses the app wording', (tester) async {
      final config = configWith({'maintenance': true});
      await tester.runAsync(config.load);
      await pumpGate(tester, MaintenancePage(config: config));
      expect(find.text('Under maintenance'), findsOneWidget);
      expect(find.text("We're making some improvements. Please check back soon."), findsOneWidget);
      config.dispose();
    });

    testWidgets('update required shows both versions and the store button', (tester) async {
      final config = configWith({'androidVersion': '1.0.4', 'forceUpdate': true}, version: '1.0.3');
      await tester.runAsync(config.load);
      expect(config.storeUrl, isNull);
      await pumpGate(tester, UpdateRequiredPage(config: config));
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Your version 1.0.3 · Latest 1.0.4'), findsOneWidget);
      // No store link set: no button, a note instead.
      expect(find.text('Update'), findsNothing);
      expect(find.text('Please update the app from the store.'), findsOneWidget);

      final linked = configWith({
        'androidVersion': '1.0.4',
        'forceUpdate': true,
        'androidStoreUrl': 'https://play.google.com/store/apps/details?id=com.eaaktech.azin',
      }, version: '1.0.3');
      await tester.runAsync(linked.load);
      await pumpGate(tester, UpdateRequiredPage(config: linked));
      expect(find.widgetWithText(FilledButton, 'Update'), findsOneWidget);
      config.dispose();
      linked.dispose();
    });

    testWidgets('the banner tells an older version that an update is out', (tester) async {
      final config = configWith({'androidVersion': '1.0.4'}, version: '1.0.3');
      await tester.runAsync(config.load);
      expect(config.mode, AppMode.demo);
      expect(config.updateAvailable, isTrue);
      await pumpGate(
        tester,
        Scaffold(body: UpdateAvailableBanner(config: config)),
        locale: const Locale('ckb'),
      );
      expect(find.text('وەشانێکی نوێ بەردەستە. نوێی بکەرەوە بۆ چوونەژوورەوە و مامەڵەکردن.'), findsOneWidget);
      config.dispose();
    });
  });
}
