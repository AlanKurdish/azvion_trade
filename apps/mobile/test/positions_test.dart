import 'dart:async';

import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/positions/data/positions_datasource.dart';
import 'package:azin_forex/features/positions/presentation/pages/positions_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A gram of gold: a custom pair, priced by a formula from the ounce (XAUUSD).
Map<String, dynamic> _gram(Map<String, dynamic> more) => {
      'id': 't1',
      'symbolId': 'gram',
      'symbol': {'displayName': 'Gold / g', 'mtSymbol': 'XAUUSD'},
      'type': 'BUY',
      'openPrice': '4717.93',
      'customerPrice': '176.3',
      'commission': '25',
      'openedAt': '2026-12-20T09:30:00.000Z',
      ...more,
    };

class FakePositions implements PositionsDatasource {
  List<dynamic> open = [_gram({'status': 'OPEN'})];
  List<dynamic> closed = [];

  /// While set, the list of open trades is still on its way.
  Completer<void>? openGate;

  @override
  Future<List<dynamic>> getOpenPositions() async {
    await openGate?.future;
    return open;
  }

  @override
  Future<Map<String, dynamic>> getHistory({int page = 1, int limit = 20, DateTime? fromDate, DateTime? toDate}) async =>
      {'trades': closed, 'total': closed.length, 'page': page};

  @override
  Future<Map<String, dynamic>> getStats() async => {'balance': 100, 'closedTradesCount': closed.length};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSocket implements WebSocketClient {
  final streams = <String, StreamController<dynamic>>{};

  @override
  Stream<dynamic> on(String event) => streams.putIfAbsent(event, StreamController.broadcast).stream;

  void price(Map<String, dynamic> data) => streams['price:update']!.add(data);

  void tradeClosed() => streams['trade:closed']!.add({'tradeId': 't1'});

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late FakePositions server;
  late FakeSocket socket;

  setUp(() async {
    await sl.reset();
    sl.registerSingleton<PositionsDatasource>(server = FakePositions());
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en')}) async {
    tester.view.physicalSize = const Size(1080, 2340);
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

  testWidgets('an open trade shows the price it was bought at and the pair\'s price now', (tester) async {
    await pump(tester);
    expect(find.text('Bought at'), findsOneWidget);
    expect(find.text(r'$176.30'), findsOneWidget);

    socket.price({'symbol': 'XAUUSD', 'symbolId': 'gram', 'formulaPrice': 151.45});
    await tester.pumpAndSettle();
    expect(find.text(r'$151.450'), findsOneWidget);
  });

  testWidgets('an open trade never shows the price of another pair on the same metal', (tester) async {
    await pump(tester);
    socket.price({'symbol': 'XAUUSD', 'symbolId': 'kilo', 'formulaPrice': 151446});
    await tester.pumpAndSettle();
    expect(find.text(r'$151446.00'), findsNothing);

    // A pair without a formula is sent without an id.
    socket.price({'symbol': 'XAUUSD', 'formulaPrice': 4710.5});
    await tester.pumpAndSettle();
    expect(find.text(r'$4710.50'), findsOneWidget);
  });

  testWidgets('the history shows the price a trade was bought and closed at', (tester) async {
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
    expect(find.text(r'$176.30'), findsOneWidget);
    expect(find.text('Closed at'), findsOneWidget);
    expect(find.text(r'$151.70'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
    socket.tradeClosed();
    await tester.pumpAndSettle();
    expect(find.text('Closed at'), findsOneWidget);
    expect(find.text(r'$151.70'), findsOneWidget);
  });

  testWidgets('a trade that closes while the open trades are shown leaves them', (tester) async {
    await pump(tester);
    expect(find.text('Gold / g'), findsOneWidget);
    server.open = [];
    socket.tradeClosed();
    await tester.pumpAndSettle();
    expect(find.text('Gold / g'), findsNothing);
    expect(find.text('Open Trades · 0'), findsOneWidget);
  });

  testWidgets('a late list of open trades does not replace the history', (tester) async {
    server.closed = [closedGram];
    await pump(tester);
    server.openGate = Completer<void>();
    socket.tradeClosed();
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
