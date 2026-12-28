import 'dart:async';

import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/positions/data/positions_datasource.dart';
import 'package:azin_forex/features/positions/presentation/pages/positions_page.dart';
import 'package:azin_forex/features/positions/presentation/widgets/open_orders.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// 12:30:15 on this computer's clock, the way the server sends it.
final _openedAt = DateTime(2026, 12, 20, 12, 30, 15).toUtc().toIso8601String();

/// A gram of gold: a custom pair, priced by a formula from the ounce (XAUUSD). It was streamed at
/// 151.30 when it was bought; the server stores that price with the fee of 25 added.
Map<String, dynamic> _gram(Map<String, dynamic> more) => {
      'id': 't1',
      'symbolId': 'gram',
      'symbol': {'displayName': 'Gold / g', 'mtSymbol': 'XAUUSD'},
      'type': 'BUY',
      'openPrice': '4717.93',
      'customerPrice': '176.3',
      'commission': '25',
      'lotSize': '0.0700',
      'openDebit': '201.3',
      'mtOrderId': '99101',
      'openedAt': _openedAt,
      ...more,
    };

class FakePositions implements PositionsDatasource {
  List<dynamic> open = [_gram({'status': 'OPEN'})];
  List<dynamic> closed = [];

  /// While set, the list of open trades is still on its way.
  Completer<void>? openGate;

  /// The profit of the closed trades in the asked days; null from a server that does not send it.
  num? historyPnl = -24.6;
  final closeCalls = <String>[];
  Completer<Map<String, dynamic>>? closeGate;

  @override
  Future<Map<String, dynamic>> closeTrade(String tradeId) async {
    closeCalls.add(tradeId);
    return await closeGate?.future ?? {};
  }

  @override
  Future<List<dynamic>> getOpenPositions() async {
    await openGate?.future;
    return open;
  }

  @override
  Future<Map<String, dynamic>> getHistory({int page = 1, int limit = 20, DateTime? fromDate, DateTime? toDate}) async =>
      {'trades': closed, 'total': closed.length, 'page': page, 'totalPnl': ?historyPnl};

  @override
  Future<Map<String, dynamic>> getStats() async =>
      {'balance': 100, 'totalDeposit': 500, 'totalWithdrawal': 400, 'totalPnl': 1234.5, 'closedTradesCount': 7};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakePositions server;
  late FakeSocket socket;

  setUp(() async {
    await sl.reset();
    sl.registerSingleton<PositionsDatasource>(server = FakePositions());
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en'), Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.allDelegates,
      home: const PositionsPage(),
    ));
    await tester.pumpAndSettle();
  }

  final row = find.byKey(const Key('order_t1'));
  Finder inRow(String text) => find.descendant(of: row, matching: find.text(text));

  Future<void> price(WidgetTester tester, Map<String, dynamic> more) async {
    socket.send('price:update', <String, dynamic>{'symbol': 'XAUUSD', ...more});
    await tester.pumpAndSettle();
  }

  Future<void> profit(WidgetTester tester, num net, {String id = 't1', num swap = 0}) async {
    socket.send('trade:pnl', <String, dynamic>{'tradeId': id, 'netPnl': net, 'mtProfit': net + 25, 'swap': swap, 'openPrice': 4717.93, 'currentPrice': 4717.85});
    await tester.pumpAndSettle();
  }

  group('open orders, as in MetaTrader:', () {
    testWidgets('symbol, side, the streamed price it was opened at, price now, open time and profit', (tester) async {
      await pump(tester);
      expect(inRow('Gold / g, buy'), findsOneWidget);
      expect(inRow('151.30 → —'), findsOneWidget);
      expect(inRow('2026.12.20 12:30:15'), findsOneWidget);
      // The fee is all there is to it before the first live figure.
      expect(inRow('-25.00'), findsOneWidget);

      await price(tester, {'symbolId': 'gram', 'formulaPrice': 151.45});
      await profit(tester, -24.6);
      expect(inRow('151.30 → 151.45'), findsOneWidget);
      expect(inRow('-24.60'), findsOneWidget);
      expect(find.text('-24.60 USD'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
      // The ounce, which the pair is hedged with, is not the customer's price.
      expect(find.textContaining('4717'), findsNothing);
      expect(find.textContaining('4,717'), findsNothing);
      // Nor is the open price the one with the fee on it.
      expect(find.textContaining('176.30'), findsNothing);
    });

    testWidgets('a sale and a gain', (tester) async {
      server.open = [
        _gram({'type': 'SELL'}),
        _gram({'id': 't2'}),
      ];
      await pump(tester);
      await profit(tester, 1234.5);
      await profit(tester, 0, id: 't2');
      expect(find.text('Gold / g, sell'), findsOneWidget);
      expect(find.text('Gold / g, buy'), findsOneWidget);
      expect(inRow('1,234.50'), findsOneWidget);
      expect(find.text('0.00'), findsOneWidget);
      expect(find.text('1,234.50 USD'), findsOneWidget);
    });

    testWidgets('never the price of another pair on the same metal', (tester) async {
      await pump(tester);
      await price(tester, {'symbolId': 'kilo', 'formulaPrice': 151446});
      expect(inRow('151.30 → —'), findsOneWidget);

      // A pair without a formula is sent without an id.
      await price(tester, {'formulaPrice': 4710.5});
      expect(inRow('151.30 → 4,710.50'), findsOneWidget);
    });

    testWidgets('no lot size, no fee, and nothing of an account the app does not have', (tester) async {
      await pump(tester);
      await profit(tester, -24.6, swap: -1.5);
      await tester.tap(row);
      await tester.pumpAndSettle();
      for (final word in ['lot', 'volume', 'commission', 'fee', 'balance', 'equity', 'margin', 'level', 'swap', 'ticket', 'paid']) {
        expect(find.textContaining(RegExp(word, caseSensitive: false)), findsNothing, reason: word);
      }
      for (final value in ['0.07', '25.00', '100.00', '201.30', '276.70', '-1.50', '99101']) {
        expect(find.textContaining(value), findsNothing, reason: value);
      }
    });

    testWidgets('without any, only that is said', (tester) async {
      server.open = [];
      await pump(tester);
      expect(find.text('No open positions'), findsOneWidget);
      expect(find.textContaining('USD'), findsNothing);
      expect(find.text('Tap a trade to close it'), findsNothing);
    });

    testWidgets('a tap shows the button that closes it', (tester) async {
      await pump(tester);
      await profit(tester, -24.6);
      expect(find.text('Close Position'), findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close Position'));
      await tester.pumpAndSettle();
      expect(server.closeCalls, isEmpty);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();
      expect(server.closeCalls, ['t1']);
    });

    testWidgets('a second tap hides the button', (tester) async {
      await pump(tester);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Close Position'), findsOneWidget);
      await tester.tap(inRow('Gold / g, buy'));
      await tester.pumpAndSettle();
      expect(find.text('Close Position'), findsNothing);
    });

    testWidgets('holding a trade offers to close it', (tester) async {
      await pump(tester);
      await tester.longPress(row);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(server.closeCalls, isEmpty);
    });

    testWidgets('a trade being closed stays marked while prices keep coming, and cannot be closed twice', (tester) async {
      server.closeGate = Completer();
      await pump(tester);
      await tester.longPress(row);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pump(const Duration(milliseconds: 400));
      final spinner = find.descendant(of: row, matching: find.byType(CircularProgressIndicator));
      expect(spinner, findsOneWidget);

      socket.send('price:update', <String, dynamic>{'symbol': 'XAUUSD', 'symbolId': 'gram', 'formulaPrice': 150});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(inRow('151.30 → 150.00'), findsOneWidget);
      expect(spinner, findsOneWidget);
      await tester.longPress(row);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AlertDialog), findsNothing);

      server.closeGate!.completeError(Exception('no market'));
      await tester.pumpAndSettle();
      expect(spinner, findsNothing);
      // The price that came meanwhile is not lost.
      expect(inRow('151.30 → 150.00'), findsOneWidget);
      expect(server.closeCalls, ['t1']);
    });

    for (final code in ['en', 'ar', 'ckb']) {
      testWidgets('fit a small phone with large text ($code)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const name = 'مسقاڵی زێڕی عێراقی عەیارە ٢١ بە نرخی بازاڕ';
        server.open = [
          _gram({
            'symbol': {'displayName': name, 'mtSymbol': 'XAUUSD'},
            'customerPrice': '1250000',
            'openDebit': '123456.78',
          }),
        ];
        await pump(tester, locale: Locale(code), size: const Size(320, 640));
        await price(tester, {'symbolId': 'gram', 'formulaPrice': 1251000});
        await profit(tester, -123456.78);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(OpenOrders), const Offset(0, -500));
        await tester.pumpAndSettle();

        final t = AppLocalizations(Locale(code));
        // Read from left to right in every language: first the open price, then the price now.
        final prices = tester.widget<Text>(find.text('1,249,975.00 → 1,251,000.00'));
        expect(prices.textDirection, TextDirection.ltr);
        await tester.tap(find.textContaining('$name, ${t.tr('buy').toLowerCase()}'));
        await tester.pumpAndSettle();
        expect(find.text(t.tr('closePosition')), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(t.tr('tapOrderHint'), isNot('tapOrderHint'));
      });
    }
  });

  testWidgets('the history shows the streamed price a trade was bought and closed at', (tester) async {
    server.closed = [
      _gram({
        'status': 'CLOSED',
        'closePrice': '4717.85',
        'customerClosePrice': '151.7',
        'profitLoss': '-24.6',
        'closedAt': '2026-12-20T10:45:00.000Z',
      }),
    ];
    await pump(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Bought at'), findsOneWidget);
    expect(find.text(r'$151.30'), findsOneWidget);
    expect(find.text(r'$176.30'), findsNothing);
    expect(find.text('Closed at'), findsOneWidget);
    expect(find.text(r'$151.70'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the history shows profit and loss:', () {
    final closed = _gram({'status': 'CLOSED', 'customerClosePrice': '151.7', 'profitLoss': '-24.6', 'closedAt': '2026-12-20T10:45:00.000Z'});
    final total = find.byKey(const Key('historyPnl'));
    Finder inTotal(String text) => find.descendant(of: total, matching: find.text(text));

    Future<void> openHistory(WidgetTester tester) async {
      await pump(tester);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
    }

    testWidgets('of all the trades and of each, and nothing of the wallet', (tester) async {
      server.closed = [closed, _gram({'id': 't2', 'status': 'CLOSED', 'customerClosePrice': '190', 'profitLoss': '1250'})];
      server.historyPnl = 1225.4;
      await openHistory(tester);
      expect(inTotal('Total P/L'), findsOneWidget);
      expect(inTotal(r'+$1,225.40'), findsOneWidget);
      expect(inTotal('2 closed trades'), findsOneWidget);
      expect(find.text(r'-$24.60'), findsOneWidget);
      expect(find.text(r'+$1,250.00'), findsOneWidget);
      for (final word in ['Balance', 'Deposit', 'Withdraw', 'Equity', 'Margin']) {
        expect(find.textContaining(word), findsNothing, reason: word);
      }
    });

    testWidgets('of everything when the server does not know the chosen days', (tester) async {
      server.closed = [closed];
      server.historyPnl = null;
      await openHistory(tester);
      expect(inTotal(r'+$1,234.50'), findsOneWidget);
    });

    testWidgets('zero has no sign, and no trades are said to be none', (tester) async {
      server.historyPnl = 0;
      await openHistory(tester);
      expect(inTotal(r'$0.00'), findsOneWidget);
      expect(inTotal('0 closed trades'), findsOneWidget);
      expect(find.text('No trade history'), findsOneWidget);
    });
  });

  testWidgets('the history never shows the ounce price as the price of a custom pair', (tester) async {
    server.closed = [
      _gram({'status': 'CLOSED', 'closePrice': '4717.85', 'customerClosePrice': null, 'profitLoss': '-24.6'}),
    ];
    await pump(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4717'), findsNothing);
    expect(find.text('—'), findsOneWidget);
  });

  test('the price a trade was opened at is the paid one without the fee', () {
    // A real trade: half a kilo more than a kilo of silver, streamed at 2130.68.
    expect(openedPriceOf({'customerPrice': '2138.43', 'commission': '7.75'}), closeTo(2130.68, 0.001));
    expect(openedPriceOf({'customerPrice': '3956.66', 'commission': '0'}), 3956.66);
    expect(openedPriceOf({'customerPrice': '3956.66'}), 3956.66);
    // Not known: never a negative price.
    expect(openedPriceOf({'customerPrice': null, 'commission': '7.75'}), 0);
    expect(openedPriceOf({'commission': '7.75'}), 0);
  });

  final closedGram = _gram({
    'status': 'CLOSED',
    'customerClosePrice': '151.7',
    'profitLoss': '-24.6',
    'closedAt': '2026-12-20T10:45:00.000Z',
  });

  testWidgets('a trade that closes while the history is open appears there', (tester) async {
    await pump(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Closed at'), findsNothing);

    server.open = [];
    server.closed = [closedGram];
    socket.send('trade:closed', {'tradeId': 't1'});
    await tester.pumpAndSettle();
    expect(find.text('Closed at'), findsOneWidget);
    expect(find.text(r'$151.70'), findsOneWidget);
  });

  testWidgets('a trade that closes while the open trades are shown leaves them', (tester) async {
    await pump(tester);
    expect(row, findsOneWidget);
    server.open = [];
    socket.send('trade:closed', {'tradeId': 't1'});
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('Open Trades · 0'), findsOneWidget);
  });

  testWidgets('a late list of open trades does not replace the history', (tester) async {
    server.closed = [closedGram];
    await pump(tester);
    server.openGate = Completer<void>();
    socket.send('trade:closed', {'tradeId': 't1'});
    await tester.pump();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Closed at'), findsOneWidget);

    server.openGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Closed at'), findsOneWidget);
  });

  for (final code in ['ar', 'ckb']) {
    testWidgets('both prices have a label in $code', (tester) async {
      server.closed = [
        _gram({'status': 'CLOSED', 'customerClosePrice': '151.7', 'profitLoss': '-24.6', 'closedAt': '2026-12-20T10:45:00.000Z'}),
      ];
      await pump(tester, locale: Locale(code));
      final t = AppLocalizations(Locale(code));
      await tester.tap(find.text(t.tr('history')));
      await tester.pumpAndSettle();
      for (final key in ['boughtAt', 'closedAt']) {
        expect(t.tr(key), isNot(anyOf(key, AppLocalizations(const Locale('en')).tr(key))));
        expect(find.text(t.tr(key)), findsOneWidget);
      }
    });
  }
}
