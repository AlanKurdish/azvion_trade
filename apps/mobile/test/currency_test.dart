import 'package:azin_forex/core/currency/currency_prefs.dart';
import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/gold_prices/presentation/gold_prices_page.dart';
import 'package:azin_forex/features/positions/presentation/pages/positions_page.dart';
import 'package:azin_forex/features/profile/presentation/pages/demo_profile_page.dart';
import 'package:azin_forex/features/profile/presentation/pages/profile_page.dart';
import 'package:azin_forex/features/trade/presentation/pages/symbols_page.dart';
import 'package:azin_forex/features/trade/presentation/pages/trade_detail_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Prices in dollars or in dinars, as the user chooses, and the price shown under a pair to compare it with.
void main() {
  late FakeSocket socket;
  late FakeServer server;

  Map<String, dynamic> pair(String id, String name, {String? category, Map<String, dynamic>? compare}) => {
    'id': id,
    'name': name,
    'displayName': name,
    'mtSymbol': 'XAGUSD',
    'categoryId': category,
    'commissionUser': '2',
    'compare': compare,
  };
  final bar = pair('bar', 'Silver bar', compare: {'metal': null, 'displayName': '1 kilo silver', 'amountLabel': null});

  Map<String, dynamic> category(String id, String name) => {'id': id, 'nameEn': name, 'nameAr': name, 'nameCkb': name};
  Map<String, dynamic> product(String id, num price, String currency, {num? usd, num? iqd, bool live = false}) => {
    'id': id,
    'nameEn': id,
    'price': price,
    'currency': currency,
    'priceUsd': usd,
    'priceIqd': iqd,
    'isLive': live,
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await sl.reset();
    initDependencies();
    sl.allowReassignment = true;
    server = FakeServer({
      '/slideshow': <Object>[],
      '/symbols': [bar],
      '/symbol-categories': <Object>[],
      '/trades/open': <Object>[],
      '/debit-cards/mine': <Object>[],
      '/users/me': {'id': 'u1', 'firstName': 'Test', 'lastName': 'User', 'phone': '1', 'balance': {'amount': '10'}},
      '/gold-prices': {
        'usdToIqd': 1615,
        'groups': [
          {
            'id': 'g',
            'nameEn': 'Rings',
            'items': [
              product('dollars', 100, 'USD', usd: 100, iqd: 161500, live: true),
              product('dinars', 500000, 'IQD', usd: 309.6, iqd: 500000),
              product('odd', 7, '0'),
            ],
          },
        ],
      },
    });
    sl.registerSingleton<ApiClient>(server.client());
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> open(WidgetTester tester, Widget page, {Size size = const Size(360, 780), Locale locale = const Locale('en')}) async {
    tester.view.physicalSize = size * 3;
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

  /// 100 dollars for the pair [id], as the new server streams it, or as an older one does.
  Future<void> price(WidgetTester tester, {String id = 'bar', bool old = false, Map<String, dynamic>? compare}) async {
    socket.send('price:update', <String, dynamic>{
      'symbol': 'XAGUSD',
      'symbolId': id,
      'formulaPrice': 100,
      'tradeMode': 4,
      if (!old) ...{'formulaPriceIqd': 161500, 'usdToIqd': 1615, 'compare': ?compare},
    });
    await tester.pumpAndSettle();
  }

  final toDinars = find.byKey(const ValueKey('currency_iqd'));
  final toDollars = find.byKey(const ValueKey('currency_usd'));

  group('the choice', () {
    test('is dollars, and cannot be changed, until the server has told the rate', () async {
      final prefs = CurrencyPrefs();
      await prefs.ready;
      expect(prefs.available, isFalse);
      await prefs.choose(PriceCurrency.iqd);
      expect(prefs.shown, PriceCurrency.usd);
      for (final nonsense in [null, 0, -5, 'x', double.nan]) {
        prefs.heard(nonsense);
        expect(prefs.available, isFalse);
      }
      prefs.heard(1615);
      expect(prefs.shown, PriceCurrency.iqd);
      expect(prefs.amount(2), 3230);
      expect(prefs.amount(2, iqd: 3230.5, fee: 1), 4845.5);
    });

    test('stays for the next start', () async {
      await CurrencyPrefs().choose(PriceCurrency.iqd);
      final next = CurrencyPrefs()..heard(1615);
      await next.ready;
      expect(next.chosen, PriceCurrency.iqd);
    });

    test('follows a new rate, and says so once', () async {
      final prefs = CurrencyPrefs()..heard(1615);
      await prefs.ready;
      var told = 0;
      prefs.addListener(() => told++);
      prefs
        ..heard(1615)
        ..heard(1600)
        ..heard(1600);
      expect(told, 1);
      await prefs.choose(PriceCurrency.iqd);
      expect(prefs.amount(2), 3200);
    });
  });

  group('Markets', () {
    testWidgets('goes from dollars to dinars and back, with the fee', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester);
      expect(find.text('100.00'), findsOneWidget);
      expect(find.text('102.00'), findsOneWidget);
      expect(find.text('USD'), findsNWidgets(3)); // on the switch and on both prices

      await tester.tap(toDinars);
      await tester.pumpAndSettle();
      expect(find.text('161,500.00'), findsOneWidget);
      expect(find.text('164,730.00'), findsOneWidget);
      expect(find.text('100.00'), findsNothing);
      expect(find.text('IQD'), findsNWidgets(3));

      await tester.tap(toDollars);
      await tester.pumpAndSettle();
      expect(find.text('100.00'), findsOneWidget);
    });

    testWidgets('has no switch while the server only knows dollars', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester, old: true);
      expect(find.text('100.00'), findsOneWidget);
      expect(toDinars, findsNothing);
    });

    testWidgets('shows the price to compare with in the same card, in the same currency', (tester) async {
      await open(tester, const SymbolsPage());
      await price(tester);
      expect(find.text('1 kilo silver'), findsNothing); // no price for it yet
      await price(tester, compare: {'price': 64.3, 'priceIqd': 103844.5});
      expect(find.text('1 kilo silver'), findsOneWidget);
      expect(find.text('64.30 USD'), findsOneWidget);
      final card = tester.getRect(find.byKey(const ValueKey('pair_bar')));
      expect(card.contains(tester.getCenter(find.text('64.30 USD'))), isTrue);

      await tester.tap(toDinars);
      await tester.pumpAndSettle();
      expect(find.text('103,844.50 IQD'), findsOneWidget);
    });

    testWidgets('names the market price of gold in the language of the user', (tester) async {
      server.answers['/symbols'] = [
        pair('lira', 'Lira', compare: {'metal': 'XAUUSD', 'displayName': null, 'amountLabel': null}),
      ];
      for (final (locale, name) in [('en', 'Gold ounce'), ('ar', 'أونصة الذهب'), ('ckb', 'ئۆنسەی زێڕ')]) {
        await open(tester, const SymbolsPage(), locale: Locale(locale));
        await price(tester, id: 'lira', compare: {'price': 4000, 'priceIqd': 6460000});
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('puts the pairs under their categories, the rest at the end', (tester) async {
      server.answers['/symbol-categories'] = [category('gold', 'Gold'), category('empty', 'Empty'), category('silver', 'Silver')];
      server.answers['/symbols'] = [
        pair('a', 'Alone'),
        pair('h', 'Hidden category', category: 'inactive'),
        pair('s', 'Silver kilo', category: 'silver'),
        pair('g', 'Gold lira', category: 'gold'),
      ];
      await open(tester, const SymbolsPage(), size: const Size(360, 1400));
      double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
      final order = ['heading_gold', 'pair_g', 'heading_silver', 'pair_s', 'heading_', 'pair_a', 'pair_h'];
      expect([for (final key in order) top(key)], [for (final key in order) top(key)]..sort());
      expect(find.byKey(const ValueKey('heading_empty')), findsNothing);

      // A chosen category needs no heading; "Other" has every pair that is in none of them.
      await tester.drag(find.text('All'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AnimatedContainer, 'Other'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('heading_')), findsNothing);
      expect(find.byKey(const ValueKey('pair_a')), findsOneWidget);
      expect(find.byKey(const ValueKey('pair_h')), findsOneWidget);
      expect(find.byKey(const ValueKey('pair_g')), findsNothing);
    });
  });

  testWidgets('the buy page shows dinars, and what is taken from the balance in dollars', (tester) async {
    await sl<CurrencyPrefs>().choose(PriceCurrency.iqd);
    await open(tester, TradeDetailPage(symbol: bar));
    await price(tester, compare: {'price': 64.3, 'priceIqd': 103844.5});
    expect(find.text('161,500.00'), findsOneWidget);
    expect(find.text('164,730.00'), findsOneWidget);
    expect(find.text('164,730.00 IQD'), findsOneWidget);
    expect(find.text('1 kilo silver'), findsOneWidget);
    expect(find.text('103,844.50 IQD'), findsOneWidget);
    // The balance is in dollars.
    expect(find.textContaining(r'· $102.00'), findsOneWidget);
    await tester.tap(toDollars);
    await tester.pumpAndSettle();
    expect(find.text('100.00'), findsOneWidget);
    expect(find.text(r'$102.00'), findsOneWidget);
  });

  group('an active trade', () {
    final compared = find.descendant(of: find.byKey(const Key('order_t1')), matching: find.byKey(const ValueKey('comparison')));

    setUp(() {
      server.answers['/trades/open'] = [
        {
          'id': 't1',
          'symbolId': 'bar',
          'symbol': {'displayName': 'Silver bar', 'mtSymbol': 'XAGUSD', 'name': 'Silver bar'},
          'type': 'BUY',
          'customerPrice': '97',
          'commission': '2',
          'openedAt': '2026-12-28T09:30:00.000Z',
        },
      ];
    });

    testWidgets('has the price to compare with under it, in dollars like the trade itself', (tester) async {
      await sl<CurrencyPrefs>().choose(PriceCurrency.iqd);
      await open(tester, const PositionsPage());
      expect(compared, findsNothing); // no price yet
      await price(tester, compare: {'price': 64.3, 'priceIqd': 103844.5});
      expect(find.text('95.00 → 100.00'), findsOneWidget);
      expect(find.descendant(of: compared, matching: find.text('1 kilo silver')), findsOneWidget);
      expect(find.descendant(of: compared, matching: find.text('64.30 USD')), findsOneWidget);
    });

    testWidgets('is shown without it when the pair has none, or the pairs cannot be loaded', (tester) async {
      server.answers.remove('/symbols');
      await open(tester, const PositionsPage());
      await price(tester, compare: {'price': 64.3, 'priceIqd': 103844.5});
      expect(find.text('95.00 → 100.00'), findsOneWidget);
      expect(compared, findsNothing);
    });

    for (final locale in ['en', 'ar', 'ckb']) {
      testWidgets('with it fits a small phone ($locale)', (tester) async {
        await open(tester, const PositionsPage(), size: const Size(320, 640), locale: Locale(locale));
        await price(tester, compare: {'price': 115497.81, 'priceIqd': 186528963.15});
        expect(compared, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('products', () {
    Finder inCard(String id, String text) =>
        find.descendant(of: find.byKey(ValueKey('goldCard_$id')), matching: find.textContaining(text, findRichText: true));

    testWidgets('are in the currency they were set in until one is chosen, then all in that one', (tester) async {
      await open(tester, const GoldPricesPage());
      expect(inCard('dollars', '100.00'), findsOneWidget);
      expect(inCard('dinars', '500,000.00'), findsOneWidget);

      await tester.tap(toDinars);
      await tester.pumpAndSettle();
      expect(inCard('dollars', '161,500.00'), findsOneWidget);
      expect(inCard('dollars', 'IQD'), findsOneWidget);
      expect(inCard('dinars', '500,000.00'), findsOneWidget);
      expect(inCard('odd', '7.00'), findsOneWidget); // a currency nobody can convert

      await tester.tap(toDollars);
      await tester.pumpAndSettle();
      expect(inCard('dollars', '100.00'), findsOneWidget);
      expect(inCard('dinars', '309.60'), findsOneWidget);
      expect(inCard('dinars', 'USD'), findsOneWidget);
    });

    bool marked(WidgetTester tester, Finder button) =>
        tester.widget<Semantics>(find.ancestor(of: button, matching: find.byType(Semantics)).first).properties.selected!;

    testWidgets('of different currencies mark neither until one is chosen', (tester) async {
      await open(tester, const GoldPricesPage());
      expect((marked(tester, toDollars), marked(tester, toDinars)), (false, false));
      await tester.tap(toDollars);
      await tester.pumpAndSettle();
      expect((marked(tester, toDollars), marked(tester, toDinars)), (true, false));
    });

    testWidgets('all in dinars mark dinars before one is chosen', (tester) async {
      (((server.answers['/gold-prices']! as Map)['groups'] as List).first as Map)['items'] = [
        product('dinars', 500000, 'IQD', usd: 309.6, iqd: 500000),
      ];
      await open(tester, const GoldPricesPage());
      expect((marked(tester, toDollars), marked(tester, toDinars)), (false, true));
    });

    testWidgets('stay in the chosen currency when a new live price comes', (tester) async {
      await sl<CurrencyPrefs>().choose(PriceCurrency.iqd);
      await open(tester, const GoldPricesPage());
      socket.send('gold:prices', {
        'prices': [
          {'id': 'dollars', 'price': 200, 'priceUsd': 200, 'priceIqd': 323000},
        ],
      });
      await tester.pump(const Duration(seconds: 1));
      expect(inCard('dollars', '323,000.00'), findsOneWidget);
    });

    testWidgets('have no switch while the server only knows one price', (tester) async {
      (server.answers['/gold-prices']! as Map).remove('usdToIqd');
      await open(tester, const GoldPricesPage());
      expect(inCard('dollars', '100.00'), findsOneWidget);
      expect(toDinars, findsNothing);
    });

    for (final locale in ['en', 'ar', 'ckb']) {
      testWidgets('the title and both switches fit a small phone ($locale)', (tester) async {
        await open(tester, const GoldPricesPage(), size: const Size(320, 640), locale: Locale(locale));
        expect(toDinars, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final (name, page) in [('the profile', const ProfilePage()), ('the prices-only profile', const DemoProfilePage())]) {
    testWidgets('$name has the switch among the settings', (tester) async {
      await open(tester, page, size: const Size(360, 1600));
      expect(toDinars, findsNothing);
      sl<CurrencyPrefs>().heard(1615);
      await tester.pumpAndSettle();
      await tester.tap(toDinars);
      await tester.pumpAndSettle();
      expect(sl<CurrencyPrefs>().shown, PriceCurrency.iqd);
    });
  }
}
