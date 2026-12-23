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

/// A price is always written with two decimals, on Markets and on the buy screen.
void main() {
  late FakeSocket socket;
  final gram = <String, dynamic>{
    'id': 'gram',
    'name': 'Gold / g',
    'displayName': 'Gold / g',
    'mtSymbol': 'XAUUSD',
    'categoryId': null,
    'commissionUser': '1',
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'x', 'user_role': 'USER'});
    await sl.reset();
    initDependencies();
    sl.allowReassignment = true;
    sl.registerSingleton<ApiClient>(
      FakeServer({
        '/symbols': [gram],
        '/symbol-categories': <Object>[],
        '/trades/open': <Object>[],
      }).client(),
    );
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: page,
      ),
    );
    // Not until all is still: the buy screen shows a spinner until the first price.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> price(WidgetTester tester, num value) async {
    socket.send('price:update', <String, dynamic>{
      'symbol': 'XAUUSD',
      'symbolId': 'gram',
      'formulaPrice': value,
      'tradeMode': 4,
    });
    await tester.pumpAndSettle();
  }

  // What the pair costs now, then what "Sell" and "Buy" (with the fee of 1) say.
  final cases = <num, List<String>>{
    151.456: ['151.46', '152.46'],
    0.5: ['0.50', '1.50'],
    4: ['4.00', '5.00'],
    125000: ['125,000.00', '125,001.00'],
  };

  for (final MapEntry(key: value, value: [sell, buy]) in cases.entries) {
    testWidgets('Markets shows $value as $sell', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, value);
      expect(find.text(sell), findsOneWidget);
      expect(find.text(buy), findsOneWidget);
    });

    testWidgets('the buy screen shows $value as $sell', (tester) async {
      await open(tester, TradeDetailPage(symbol: gram));
      await price(tester, value);
      expect(find.text(sell), findsOneWidget);
      expect(find.text(buy), findsOneWidget);
      expect(find.text('\$$buy'), findsOneWidget);
      expect(find.textContaining('· \$$buy'), findsOneWidget);
    });
  }
}
