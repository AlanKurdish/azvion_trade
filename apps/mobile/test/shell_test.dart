import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/router/app_router.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/core/widgets/app_widgets.dart';
import 'package:azin_forex/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:azin_forex/features/gold_prices/presentation/gold_prices_page.dart';
import 'package:azin_forex/features/positions/presentation/pages/positions_page.dart';
import 'package:azin_forex/features/trade/presentation/pages/symbols_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:azin_forex/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  late FakeSocket socket;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await sl.reset();
    initDependencies();
    sl.allowReassignment = true;
    sl.registerSingleton<ApiClient>(
      FakeServer({
        '/slideshow': <Object>[],
        '/gold-prices': {
          'imageUrl': null,
          'updatedAt': DateTime.now().toIso8601String(),
          'groups': [
            {
              'id': 'rings',
              'nameEn': 'Rings',
              'unit': 'PIECE',
              'items': [
                {'id': 'r1', 'nameEn': 'Ring one', 'price': 2000, 'currency': 'USD'},
              ],
            },
          ],
        },
        '/symbols': [
          {'id': 's1', 'name': 'Gold', 'displayName': 'Gold', 'mtSymbol': 'XAUUSD', 'categoryId': null},
        ],
        '/symbol-categories': <Object>[],
        '/trades/open': <Object>[],
      }).client(),
    );
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> open(WidgetTester tester, Widget shell) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: shell,
      ),
    );
    await tester.pumpAndSettle();
  }

  int selected(WidgetTester tester) => tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  List<String> tabs(WidgetTester tester) => [
    for (final d in tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations) (d as NavigationDestination).label,
  ];

  testWidgets('the products are the first page after signing in', (tester) async {
    await open(tester, const MainShell());
    expect(selected(tester), 0);
    expect(tabs(tester).first, 'Home');
    expect(find.byType(GoldPricesPage), findsOneWidget);
    expect(find.text('Ring one'), findsOneWidget);
  });

  testWidgets('opening a trade shows the open trades, and a new balance leaves the tab alone', (tester) async {
    await open(tester, const MainShell());
    socket.send('balance:updated', {'balance': 10});
    socket.send('trade:closed', {'tradeId': 't1'});
    await tester.pumpAndSettle();
    expect(selected(tester), 0);
    expect(find.text('Ring one'), findsOneWidget);

    socket.send('trade:opened', {'id': 't2'});
    await tester.pumpAndSettle();
    expect(selected(tester), 2);
    expect(find.byType(PositionsPage), findsOneWidget);
  });

  testWidgets('guests start on the products too', (tester) async {
    await open(tester, BlocProvider(create: (_) => sl<AuthBloc>(), child: const GuestShell()));
    expect(selected(tester), 0);
    expect(tabs(tester), ['Home', 'Markets', 'Sign in']);
    expect(find.text('Ring one'), findsOneWidget);
  });

  testWidgets('so does the prices-only version', (tester) async {
    await open(tester, const DemoShell());
    expect(selected(tester), 0);
    expect(tabs(tester), ['Home', 'Markets', 'Profile']);
    expect(find.text('Ring one'), findsOneWidget);
  });

  testWidgets('Markets says whether the market is open', (tester) async {
    await open(tester, const SymbolsPage());
    Finder pill(String label) => find.widgetWithText(StatusPill, label);
    expect(pill('Market Open'), findsNothing);
    socket.send('price:update', <String, dynamic>{'symbol': 'XAUUSD', 'tradeMode': 4, 'bid': 1, 'ask': 1});
    await tester.pumpAndSettle();
    expect(pill('Market Open'), findsOneWidget);
    socket.send('price:update', <String, dynamic>{'symbol': 'XAUUSD', 'tradeMode': 0, 'bid': 1, 'ask': 1});
    await tester.pumpAndSettle();
    expect(pill('Market Closed'), findsOneWidget);
  });
}
