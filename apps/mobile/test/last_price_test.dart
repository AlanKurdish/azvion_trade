import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/trade/presentation/pages/symbols_page.dart';
import 'package:azin_forex/features/trade/presentation/pages/trade_detail_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// While the market is closed the server sends the last price it has, with `live: false`.
void main() {
  late FakeSocket socket;

  final lira = {'id': 'lira', 'name': 'Lira', 'displayName': 'Lira', 'mtSymbol': 'XAUUSD', 'commissionUser': '2'};
  final kilo = {'id': 'kilo', 'name': 'Kilo', 'displayName': 'Kilo', 'mtSymbol': 'XAGUSD', 'commissionUser': '2'};

  const at = '2026-12-30T17:41:07.000Z';
  final shownAt = DateTime.parse(at).toLocal().toString().substring(0, 16);

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await sl.reset();
    initDependencies();
    sl.allowReassignment = true;
    final server = FakeServer({
      '/symbols': [lira, kilo],
      '/symbol-categories': <Object>[],
    });
    sl.registerSingleton<ApiClient>(server.client());
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> open(WidgetTester tester, Widget page, {Locale locale = const Locale('en')}) async {
    tester.view.physicalSize = const Size(360, 780) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.darkTheme,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: page,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> price(WidgetTester tester, num value, {String id = 'lira', int mode = 4, bool? live, String? at}) async {
    socket.send('price:update', <String, dynamic>{
      'symbol': id == 'lira' ? 'XAUUSD' : 'XAGUSD',
      'symbolId': id,
      'formulaPrice': value,
      'formulaPriceIqd': value * 1615,
      'usdToIqd': 1615,
      'tradeMode': mode,
      'live': ?live,
      if (live != null) 'at': at,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  final inLira = find.byKey(const ValueKey('pair_lira'));
  Finder lira_(String text) => find.descendant(of: inLira, matching: find.text(text));

  group('Markets', () {
    testWidgets('shows the last price, since when, and that the market is closed', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, 1000, live: false, at: at);
      expect(lira_('1,000.00'), findsOneWidget);
      expect(lira_('1,002.00'), findsOneWidget);
      expect(lira_('CLOSED'), findsOneWidget);
      expect(lira_('Last price'), findsOneWidget);
      expect(lira_(shownAt), findsOneWidget);
      expect(lira_('Waiting for live price...'), findsNothing);
      expect(find.text('Market Closed'), findsOneWidget);

      // It opens: the first live price takes over.
      await price(tester, 1010, live: true, at: at);
      expect(lira_('1,010.00'), findsOneWidget);
      expect(lira_('OPEN'), findsOneWidget);
      expect(lira_('Last price'), findsNothing);
      expect(find.text('Market Open'), findsOneWidget);
    });

    testWidgets('keeps a pair whose market the broker has closed', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, 1000, mode: 0, live: false, at: at);
      await price(tester, 1280, id: 'kilo', live: true, at: at);
      expect(lira_('1,000.00'), findsOneWidget);
      expect(lira_('CLOSED'), findsOneWidget);
      expect(find.text('Market Open'), findsOneWidget); // silver is
    });

    testWidgets('does not make up a time that the server does not know', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, 1000, live: false);
      expect(lira_('Last price'), findsOneWidget);
      expect(find.byKey(const ValueKey('last_price_at')), findsNothing);
    });

    testWidgets('takes the prices of an older server as live', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, 1000);
      expect(lira_('OPEN'), findsOneWidget);
      expect(lira_('Last price'), findsNothing);
    });
  });

  group('the buy page', () {
    FilledButton button(WidgetTester tester) => tester.widget(find.byWidgetPredicate((w) => w is FilledButton));

    testWidgets('shows the last price, and does not sell at it', (tester) async {
      await open(tester, TradeDetailPage(symbol: lira));
      await price(tester, 1000, live: false, at: at);
      expect(find.text('1,000.00'), findsOneWidget);
      expect(find.text('CLOSED'), findsOneWidget);
      expect(find.text('Live'), findsNothing);
      expect(find.text('Last price'), findsOneWidget);
      expect(find.text(shownAt), findsOneWidget);
      expect(find.text('Market Closed'), findsOneWidget); // on the button
      expect(button(tester).onPressed, isNull);

      await price(tester, 1010, live: true, at: at);
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Last price'), findsNothing);
      expect(button(tester).onPressed, isNotNull);
    });

    testWidgets('does not sell what the broker has closed either', (tester) async {
      await open(tester, TradeDetailPage(symbol: lira));
      await price(tester, 1000, mode: 0, live: true, at: at);
      expect(button(tester).onPressed, isNull);
    });
  });

  for (final locale in ['en', 'ar', 'ckb']) {
    testWidgets('the last price fits a small phone ($locale)', (tester) async {
      await open(tester, const SymbolsPage(), locale: Locale(locale));
      await price(tester, 123456.78, live: false, at: at);
      expect(lira_(shownAt), findsOneWidget);
      await open(tester, TradeDetailPage(symbol: lira), locale: Locale(locale));
      await price(tester, 123456.78, live: false, at: at);
      expect(find.text(shownAt), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
