import 'dart:async';

import 'package:azin_forex/core/currency/currency_prefs.dart';
import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/core/utils/price_format.dart';
import 'package:azin_forex/features/gold_prices/data/gold_prices_datasource.dart';
import 'package:azin_forex/features/gold_prices/data/product_prefs.dart';
import 'package:azin_forex/features/gold_prices/data/slides_datasource.dart';
import 'package:azin_forex/features/gold_prices/presentation/gold_prices_page.dart';
import 'package:azin_forex/features/gold_prices/presentation/slideshow.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/pictures.dart';

class FakeProducts implements GoldPricesDatasource {
  bool fails = false;
  String? pagePicture;
  String coinsName = 'Coins';
  List<Map<String, dynamic>> rings = [
    {'id': 'r1', 'nameEn': 'Ring one', 'price': 2000, 'currency': 'USD'},
    {'id': 'r2', 'nameEn': 'Ring two', 'price': 3317.69, 'currency': 'USD'},
    {'id': 'r3', 'nameEn': 'Ring three', 'price': 6684590, 'currency': 'IQD'},
    {'id': 'r4', 'nameEn': 'Ring four', 'price': 123456789.55, 'currency': 'USD'},
  ];

  @override
  Future<GoldPricesData> load() async {
    if (fails) throw Exception('offline');
    return GoldPricesData.fromJson({
      'imageUrl': pagePicture,
      'updatedAt': DateTime.now().toIso8601String(),
      'groups': [
        {'id': 'rings', 'nameEn': 'Rings', 'unit': 'MITHQAL', 'items': rings},
        {
          'id': 'coins',
          'nameEn': coinsName,
          'unit': 'PIECE',
          'items': [
            {'id': 'lira', 'nameEn': 'Lira', 'price': 500, 'currency': 'USD'},
          ],
        },
      ],
    });
  }
}

class FakeSlides implements SlidesDatasource {
  FakeSlides(this.slides);
  List<Slide> slides;
  bool fails = false;
  int loads = 0;

  @override
  Future<List<Slide>> load() async {
    loads++;
    if (fails) throw Exception('offline');
    return slides;
  }
}

const _two = [
  Slide(imageUrl: '/uploads/slideshow/a.jpg', title: 'First'),
  Slide(imageUrl: '/uploads/slideshow/b.jpg', title: 'Second', link: 'https://example.com'),
];

void main() {
  late FakeProducts products;
  late FakeSlides slides;
  late Map<String, StreamController<dynamic>> server;

  setUpAll(FakePictures.install);

  setUp(() async {
    FakePictures.reset();
    await sl.reset();
    FlutterSecureStorage.setMockInitialValues({});
    products = FakeProducts();
    slides = FakeSlides(_two);
    server = {
      for (final name in ['gold:updated', 'gold:prices', 'connected', 'online:count']) name: StreamController.broadcast(),
    };
  });

  Future<void> open(
    WidgetTester tester, {
    ProductPrefs? prefs,
    Size size = const Size(360, 780),
    Locale locale = const Locale('en'),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(), // opening again is a new start of the app
        theme: theme ?? AppTheme.darkTheme,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: GoldPricesPage(
          datasource: products,
          slides: slides,
          prefs: prefs ?? ProductPrefs(),
          currency: CurrencyPrefs(),
          events: (name) => server[name]!.stream,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder card(String id) => find.byKey(ValueKey('goldCard_$id'));
  Finder heart(String id) => find.byKey(ValueKey('favorite_$id'));
  final favoritesTab = find.byKey(const ValueKey('goldTab_favorites'));

  /// How many cards stand side by side in the first row.
  int columns(WidgetTester tester) {
    final top = tester.getTopLeft(card('r1')).dy;
    return ['r1', 'r2', 'r3', 'r4'].where((id) => card(id).evaluate().isNotEmpty && tester.getTopLeft(card(id)).dy == top).length;
  }

  test('prices always show two decimals', () {
    expect(formatPrice(1250000), '1,250,000.00');
    expect(formatPrice(3317.69), '3,317.69');
    expect(formatPrice(0), '0.00');
    expect(formatPrice(85.5), '85.50');
    expect(formatPrice(0.915), anyOf('0.91', '0.92'));
    expect(formatPrice(-1200), '-1,200.00');
    expect(formatPrice(-0.001), '0.00');
  });

  group('slideshow', () {
    testWidgets('is the first thing on the page, with the products under it', (tester) async {
      await open(tester);
      final show = find.byType(HomeSlideshow);
      expect(show, findsOneWidget);
      expect(tester.getTopLeft(show).dy, lessThan(20));
      expect(find.text('First'), findsOneWidget);
      expect(tester.getBottomLeft(show).dy, lessThan(tester.getTopLeft(card('r1')).dy));
    });

    testWidgets('moves on by itself, starts over, and keeps its pace after a refresh', (tester) async {
      await open(tester);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('First'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('First'), findsOneWidget);

      // Pulling to refresh does not start a second clock.
      await tester.fling(card('r1'), const Offset(0, 400), 1200);
      await tester.pumpAndSettle();
      expect(slides.loads, 2);
      final shown = find.text('First').evaluate().isNotEmpty ? 'First' : 'Second';
      final next = shown == 'First' ? 'Second' : 'First';
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text(next), findsOneWidget);
    });

    testWidgets('gives its place to the page picture when there are no slides', (tester) async {
      slides.slides = const [];
      products.pagePicture = '/uploads/gold/page.jpg';
      await open(tester);
      expect(find.byType(HomeSlideshow), findsOneWidget);
      expect(tester.widget<HomeSlideshow>(find.byType(HomeSlideshow)).slides.single.imageUrl, '/uploads/gold/page.jpg');

      products.pagePicture = null;
      await open(tester);
      expect(find.byType(HomeSlideshow), findsNothing);
      expect(card('r1'), findsOneWidget);
    });

    testWidgets('stays when the products cannot load, and the other way round', (tester) async {
      products.fails = true;
      await open(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text("Couldn't load the products"), findsOneWidget);
      products.fails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(card('r1'), findsOneWidget);

      slides.fails = true;
      await open(tester);
      expect(find.byType(HomeSlideshow), findsNothing);
      expect(card('r1'), findsOneWidget);
    });

    testWidgets('leaves out a slide whose picture is missing', (tester) async {
      FakePictures.broken.add('/uploads/slideshow/a.jpg');
      await open(tester);
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);

      // Put back on the server: it is there again after a refresh.
      FakePictures.broken.clear();
      FakePictures.there.add('/uploads/slideshow/a.jpg');
      server['connected']!.add(null);
      for (var i = 0; i < 6; i++) {
        await tester.pump(); // a picture is read in real time, and used in that of the test
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      await tester.pumpAndSettle();
      expect(tester.widget<HomeSlideshow>(find.byType(HomeSlideshow)).slides.length, 2);
    });

    testWidgets('shows the page picture when no slide has one, and nothing when that is missing too', (tester) async {
      FakePictures.broken.addAll({'/uploads/slideshow/a.jpg', '/uploads/slideshow/b.jpg'});
      products.pagePicture = '/uploads/gold/page.jpg';
      await open(tester);
      expect(tester.widget<HomeSlideshow>(find.byType(HomeSlideshow)).slides.single.imageUrl, '/uploads/gold/page.jpg');

      FakePictures.broken.add('/uploads/gold/page.jpg');
      FakePictures.forget();
      await open(tester);
      expect(find.byType(HomeSlideshow), findsNothing);
      expect(card('r1'), findsOneWidget);
    });

    testWidgets('runs from the right in Arabic', (tester) async {
      await open(tester, locale: const Locale('ar'));
      await tester.drag(find.byType(HomeSlideshow), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
    });
  });

  group('columns', () {
    testWidgets('are three at first, and two when chosen, also after a restart', (tester) async {
      await open(tester);
      expect(columns(tester), 3);

      await tester.tap(find.byKey(const ValueKey('columns_2')));
      await tester.pumpAndSettle();
      expect(columns(tester), 2);

      await open(tester);
      expect(columns(tester), 2);

      await tester.tap(find.byKey(const ValueKey('columns_3')));
      await tester.pumpAndSettle();
      expect(columns(tester), 3);
      await open(tester);
      expect(columns(tester), 3);
    });

    for (final locale in ['en', 'ar', 'ckb']) {
      testWidgets('fit long names and prices on a small phone with large text ($locale)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        products.rings[0]['nameEn'] = 'A very long ring name that cannot fit in two short lines of a card';
        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          await open(tester, size: const Size(320, 640), locale: Locale(locale), theme: theme);
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(card('r4'), 120, scrollable: find.byType(Scrollable).first);
          expect(find.descendant(of: card('r4'), matching: find.text('123,456,789.55')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      });
    }
  });

  group('the grid', () {
    double top(WidgetTester tester, String id) => tester.getTopLeft(card(id)).dy;

    testWidgets('fills its rows with the products of every group', (tester) async {
      await open(tester);
      await tester.scrollUntilVisible(card('lira'), 120, scrollable: find.byType(Scrollable).first);
      expect(top(tester, 'lira'), top(tester, 'r4')); // the second row, not a new section
      expect(find.descendant(of: card('lira'), matching: find.text('Coins')), findsOneWidget);
    });

    testWidgets('says the group on a card only where groups are mixed', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('goldTab_coins')));
      await tester.tap(find.byKey(const ValueKey('goldTab_coins')));
      await tester.pumpAndSettle();
      expect(card('lira'), findsOneWidget);
      expect(card('r1'), findsNothing);
      expect(find.descendant(of: card('lira'), matching: find.text('Coins')), findsNothing);
    });

    testWidgets('puts groups of the same name under one tab', (tester) async {
      products.coinsName = 'Gems';
      products.rings.removeRange(2, 4);
      await open(tester);
      expect(find.byKey(const ValueKey('goldTab_coins')), findsOneWidget);

      products.coinsName = 'Rings';
      server['gold:updated']!.add(null);
      await tester.pumpAndSettle();
      // One name is no choice: no tabs beside All and Favorites, and the cards still say it.
      expect(find.byKey(const ValueKey('goldTab_rings')), findsNothing);
      expect(find.byKey(const ValueKey('goldTab_coins')), findsNothing);
      expect(find.descendant(of: card('lira'), matching: find.text('Rings')), findsOneWidget);
    });

    testWidgets('keeps the picture clear of the texts', (tester) async {
      products.rings[0].addAll({'imageUrl': '/uploads/gold/r1.jpg', 'noteEn': 'A text'});
      await open(tester);
      final picture = tester.getRect(find.descendant(of: card('r1'), matching: find.byType(GoldPicture)));
      final name = tester.getRect(find.descendant(of: card('r1'), matching: find.text('Ring one')));
      expect(name.top, greaterThanOrEqualTo(picture.bottom - 1));
      expect(picture.height, greaterThan(picture.width));
    });

    testWidgets('keeps pictures and names of a row in line when only one has a text', (tester) async {
      products.rings[0]['noteEn'] = 'A text';
      await open(tester);
      Rect of(String id, Finder f) => tester.getRect(find.descendant(of: card(id), matching: f));
      expect(of('r2', find.byType(GoldPicture)).bottom, of('r1', find.byType(GoldPicture)).bottom);
      expect(of('r2', find.text('Ring two')).top, of('r1', find.text('Ring one')).top);
      expect(tester.getSize(card('r2')), tester.getSize(card('r1')));
    });

    testWidgets('only the row with a text under a product is taller', (tester) async {
      products.rings[3]['noteEn'] = 'A text';
      await open(tester);
      await tester.scrollUntilVisible(card('r4'), 120, scrollable: find.byType(Scrollable).first);
      expect(tester.getSize(card('r4')).height, greaterThan(tester.getSize(card('r1')).height));
    });
  });

  group('favorites', () {
    testWidgets('the heart adds a product without opening it, and the tab shows only those', (tester) async {
      await open(tester);
      await tester.tap(favoritesTab);
      await tester.pumpAndSettle();
      expect(find.text('No favorites yet'), findsOneWidget);
      expect(card('r1'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('goldTab_all')));
      await tester.pumpAndSettle();
      await tester.tap(heart('r2'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('goldSheet')), findsNothing);
      expect(find.descendant(of: heart('r2'), matching: find.byIcon(Icons.favorite_rounded)), findsOneWidget);
      expect(find.descendant(of: heart('r1'), matching: find.byIcon(Icons.favorite_border_rounded)), findsOneWidget);

      await tester.tap(favoritesTab);
      await tester.pumpAndSettle();
      expect(card('r2'), findsOneWidget);
      expect(card('r1'), findsNothing);
      expect(find.text('Coins'), findsOneWidget); // only its tab: no empty section

      await tester.tap(heart('r2'));
      await tester.pumpAndSettle();
      expect(card('r2'), findsNothing);
      expect(find.text('No favorites yet'), findsOneWidget);
    });

    testWidgets('can be changed in the open product too', (tester) async {
      await open(tester);
      await tester.tap(card('r1'));
      await tester.pumpAndSettle();
      final sheetHeart = find.descendant(of: find.byKey(const ValueKey('goldSheet')), matching: find.byKey(const ValueKey('sheetFavorite')));
      expect(find.descendant(of: sheetHeart, matching: find.byIcon(Icons.favorite_border_rounded)), findsOneWidget);
      await tester.tap(sheetHeart);
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheetHeart, matching: find.byIcon(Icons.favorite_rounded)), findsOneWidget);
      expect(find.descendant(of: heart('r1'), matching: find.byIcon(Icons.favorite_rounded)), findsOneWidget);
    });

    testWidgets('are kept after a restart, also while a product is off the page', (tester) async {
      await open(tester);
      await tester.tap(heart('r1'));
      await tester.tap(heart('r2'));
      await tester.pumpAndSettle();

      final first = products.rings.removeAt(0); // hidden, or waiting for its first live price
      await open(tester);
      await tester.tap(favoritesTab);
      await tester.pumpAndSettle();
      expect(card('r2'), findsOneWidget);
      expect(card('r1'), findsNothing);

      products.rings.insert(0, first);
      server['gold:updated']!.add(null);
      await tester.pumpAndSettle();
      expect(card('r1'), findsOneWidget);
    });

    test('a change made before the saved ones are read keeps both', () async {
      FlutterSecureStorage.setMockInitialValues({'product_favorites': '["a"]'});
      final prefs = ProductPrefs();
      await prefs.toggleFavorite('b');
      expect(prefs.isFavorite('a') && prefs.isFavorite('b'), isTrue);
      final again = ProductPrefs();
      await again.ready;
      expect(again.isFavorite('a') && again.isFavorite('b'), isTrue);
    });

    test('unreadable saved values mean the defaults', () async {
      FlutterSecureStorage.setMockInitialValues({'product_favorites': '{oops', 'product_columns': '9'});
      final prefs = ProductPrefs();
      await prefs.ready;
      expect(prefs.hasFavorites, isFalse);
      expect(prefs.columns, 3);
    });
  });

  group('the text under a product', () {
    final sheet = find.byKey(const ValueKey('goldSheet'));
    Finder on(Finder place, String text) => find.descendant(of: place, matching: find.text(text));
    Finder note(Finder place, String id) => find.descendant(of: place, matching: find.byKey(ValueKey('note_$id')));

    testWidgets('stands under its price on the card and in the open product', (tester) async {
      products.rings[0]['noteEn'] = 'Price follows the gold price';
      await open(tester);
      expect(on(card('r1'), 'Price follows the gold price'), findsOneWidget);
      expect(tester.getTopLeft(note(card('r1'), 'r1')).dy, greaterThan(tester.getBottomLeft(on(card('r1'), '2,000.00')).dy));
      expect(note(card('r2'), 'r2'), findsNothing); // has none

      await tester.tap(card('r1'));
      await tester.pumpAndSettle();
      expect(on(sheet, 'Price follows the gold price'), findsOneWidget);
    });

    testWidgets('is in the language of the app, or in one the admin did write', (tester) async {
      products.rings[0].addAll({'noteEn': 'English', 'noteAr': 'عربي', 'noteCkb': 'کوردی'});
      products.rings[1]['noteEn'] = 'Only English';
      products.rings[2].addAll({'noteEn': null, 'noteAr': '', 'noteCkb': 'تەنها کوردی'});
      for (final (code, first) in [('en', 'English'), ('ar', 'عربي'), ('ckb', 'کوردی')]) {
        await open(tester, locale: Locale(code));
        expect(on(card('r1'), first), findsOneWidget, reason: code);
        expect(on(card('r2'), 'Only English'), findsOneWidget, reason: code);
        expect(on(card('r3'), 'تەنها کوردی'), findsOneWidget, reason: code);
      }
    });

    testWidgets('changes when the admin changes it', (tester) async {
      await open(tester);
      expect(note(card('r1'), 'r1'), findsNothing);
      products.rings[0]['noteEn'] = 'New text';
      server['gold:updated']!.add(null);
      await tester.pumpAndSettle();
      expect(on(card('r1'), 'New text'), findsOneWidget);
    });

    for (final locale in ['en', 'ar', 'ckb']) {
      testWidgets('fits a small phone with large text, and is whole in the open product ($locale)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final long = List.filled(25, 'Price of gold').join(' ').substring(0, 300);
        products.rings[0].addAll({'nameEn': 'A very long ring name that cannot fit in two short lines', 'noteEn': long});
        await open(tester, size: const Size(320, 640), locale: Locale(locale));
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(card('r1'));
        await tester.pumpAndSettle();
        await tester.tap(card('r1'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final text = find.descendant(of: note(sheet, 'r1'), matching: find.byType(RichText));
        expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
      });
    }
  });

  testWidgets('shows how many people are online', (tester) async {
    await open(tester);
    expect(find.textContaining('online'), findsNothing);
    server['online:count']!.add({'count': 12});
    await tester.pumpAndSettle();
    expect(find.text('12 online'), findsOneWidget);
    server['online:count']!.add('x');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
