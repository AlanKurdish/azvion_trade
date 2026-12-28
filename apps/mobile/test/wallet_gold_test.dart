import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:azin_forex/core/currency/currency_prefs.dart';
import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/gold_prices/data/gold_prices_datasource.dart';
import 'package:azin_forex/features/gold_prices/data/product_prefs.dart';
import 'package:azin_forex/features/gold_prices/data/slides_datasource.dart';
import 'package:azin_forex/features/gold_prices/presentation/gold_prices_page.dart';
import 'package:azin_forex/features/wallet/data/wallet_datasource.dart';
import 'package:azin_forex/features/wallet/data/wallet_models.dart';
import 'package:azin_forex/features/wallet/presentation/deposit_page.dart';
import 'package:azin_forex/features/wallet/presentation/wallet_page.dart';
import 'package:azin_forex/features/wallet/presentation/wallet_ui.dart';
import 'package:azin_forex/features/wallet/presentation/withdraw_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// A 1x1 PNG, so Image.memory has something real to decode.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
  0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

WalletRequest _request(String id, String type, String status, double requested, double amount) =>
    WalletRequest.fromJson({
      'id': id,
      'type': type,
      'status': status,
      'requestedAmount': requested,
      'amount': amount,
      'hasReceipt': false,
      'adminNote': status == 'APPROVED' ? 'Receipt showed 140' : null,
      'createdAt': '2026-12-06T10:00:00.000Z',
    });

class FakeWallet implements WalletDatasource {
  final calls = <String, Map<String, dynamic>>{};
  Future<WalletRequest> Function()? onDeposit;
  Future<WalletRequest> Function()? onWithdraw;
  WalletOverview? overviewValue;

  @override
  Future<WalletOverview> overview() async => overviewValue!;

  @override
  Future<WalletRequest> deposit({
    required double amount,
    required String paymentNumber,
    required Uint8List receipt,
    required String filename,
    String? note,
  }) {
    calls['deposit'] = {'amount': amount, 'number': paymentNumber, 'bytes': receipt.length, 'filename': filename, 'note': note};
    return onDeposit?.call() ?? Future.value(_request('d1', 'DEPOSIT', 'PENDING', amount, amount));
  }

  @override
  Future<WalletRequest> withdraw({required double amount, required String payoutAccount, String? payoutName, String? note}) {
    calls['withdraw'] = {'amount': amount, 'account': payoutAccount, 'name': payoutName};
    return onWithdraw?.call() ?? Future.value(_request('w1', 'WITHDRAWAL', 'PENDING', amount, amount));
  }

  @override
  Future<WalletRequest> cancel(String id) async {
    calls['cancel'] = {'id': id};
    return _request(id, 'WITHDRAWAL', 'CANCELLED', 40, 40);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class NoSlides implements SlidesDatasource {
  @override
  Future<List<Slide>> load() async => const [];
}

class FakeGold implements GoldPricesDatasource {
  @override
  Future<GoldPricesData> load() async => GoldPricesData.fromJson({
        'imageUrl': null,
        'currency': 'IQD',
        'updatedAt': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
        'groups': [
          {
            'id': 'g1',
            'nameEn': 'Gold 21K',
            'nameAr': 'ذهب عيار 21',
            'nameCkb': null,
            'unit': 'MITHQAL',
            'items': [
              {'id': 'i1', 'nameEn': 'Selling', 'nameAr': 'بيع', 'price': 1250000},
              {'id': 'i2', 'nameEn': 'Buying', 'nameAr': 'شراء', 'price': 1235000.5},
            ],
          },
          {
            'id': 'g2',
            'nameEn': 'Coins',
            'unit': 'PIECE',
            'items': [
              {'id': 'i3', 'nameEn': 'Lira', 'price': 3100000, 'imageUrl': '/uploads/gold/00000000-0000-4000-8000-000000000001.jpg'},
            ],
          },
        ],
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One item that follows the market and one with a fixed price.
class LiveGold implements GoldPricesDatasource {
  int loads = 0;
  Map<String, dynamic> ring = {'price': 2000, 'isLive': true};

  @override
  Future<GoldPricesData> load() async {
    loads++;
    return GoldPricesData.fromJson({
      'currency': 'USD',
      'updatedAt': DateTime.now().toIso8601String(),
      'groups': [
        {
          'id': 'g1',
          'nameEn': 'Rings',
          'unit': 'PIECE',
          'items': [
            {'id': 'ring', 'nameEn': 'Ring', ...ring},
            {'id': 'fixed', 'nameEn': 'Bracelet', 'price': 500, 'isLive': false},
          ],
        },
      ],
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DioException apiError(int status, Map<String, dynamic> body) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status, data: body),
    type: DioExceptionType.badResponse,
  );
}

final _fib = FibInfo.fromJson({
  'account': '0750 111 2233',
  'name': 'AZNE Company',
  'note': 'Write your phone number in the transfer note.',
  'depositsOpen': true,
  'withdrawalsOpen': true,
});

/// Records what Dio would send and answers like the backend, without a network.
class RecordingAdapter implements HttpClientAdapter {
  RequestOptions? options;
  final body = <int>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    this.options = options;
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        body.addAll(chunk);
      }
    }
    return ResponseBody.fromString(
      jsonEncode({
        'id': 'd9',
        'type': 'DEPOSIT',
        'status': 'PENDING',
        'requestedAmount': 12.5,
        'amount': 12.5,
        'hasReceipt': true,
        'createdAt': '2026-12-06T10:00:00.000Z',
      }),
      201,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late FakeWallet wallet;
  Object? popped;

  setUp(() async {
    await sl.reset();
    wallet = FakeWallet();
    popped = null;
    sl.registerSingleton<WalletDatasource>(wallet);
    sl.registerSingleton<WebSocketClient>(WebSocketClient());
  });

  /// Opens [page] from a host screen, so the page can pop with a result.
  Future<void> pumpPage(WidgetTester tester, Widget page, {Locale locale = const Locale('en'), ThemeData? theme}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.allDelegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => popped = await Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
              child: const Text('start'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    // Lazy lists build only what is on screen: scroll until it exists.
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first); // the page list, not a text field's
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  test('a deposit goes out as multipart through the app client, not as JSON', () async {
    // ApiClient defaults every request to application/json; the receipt upload must override that.
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
    final api = ApiClient();
    final adapter = RecordingAdapter();
    api.dio.httpClientAdapter = adapter;

    final req = await WalletDatasource(api).deposit(
      amount: 12.5,
      paymentNumber: ' FIB123 ',
      receipt: _png,
      filename: 'receipt.png',
      note: ' hi ',
    );

    expect(req.id, 'd9');
    expect(req.isPending, isTrue);
    final sent = adapter.options!;
    expect(sent.method, 'POST');
    expect(sent.path, endsWith('/wallet/deposits'));
    expect(sent.headers['Authorization'], 'Bearer tok');
    expect(sent.contentType, startsWith('multipart/form-data; boundary='));
    final body = latin1.decode(adapter.body);
    expect(body, contains('name="amount"\r\n\r\n12.50\r\n'));
    expect(body, contains('name="paymentNumber"\r\n\r\nFIB123\r\n'));
    expect(body, contains('name="note"\r\n\r\nhi\r\n'));
    expect(body, contains('name="receipt"; filename="receipt.png"'));
    expect(body, contains(latin1.decode(_png)));
  });

  group('amount parsing', () {
    test('reads the spellings people type', () {
      expect(parseAmount('150'), 150);
      expect(parseAmount('1,250.50'), 1250.5);
      expect(parseAmount('150,5'), 150.5);
      expect(parseAmount('1250,50'), 1250.5);
      expect(parseAmount('1,250'), 1250);
      expect(parseAmount('1,250,500.25'), 1250500.25);
      // Commas in the wrong place: ask again, don't glue the digits together.
      for (final odd in ['1,250,50', '12,50,00', '1.250,50', '1,2505', '0,250', ',50', '1,,250']) {
        expect(parseAmount(odd), isNull, reason: odd);
      }
      expect(parseAmount('٢٥٠'), 250);
      expect(parseAmount('١٢٫٥'), 12.5);
      expect(parseAmount(''), isNull);
      expect(parseAmount('1.234'), isNull);
      expect(parseAmount('abc'), isNull);
      expect(money(1250.5), r'$1,250.50');
      expect(money(-40), r'-$40.00');
    });
  });

  testWidgets('deposit first shows only the FIB number, then asks for the payment number and screenshot', (tester) async {
    var picks = 0;
    await pumpPage(
      tester,
      DepositPage(
        fib: _fib,
        picker: (_) async {
          picks++;
          return (bytes: _png, name: 'shot.png');
        },
      ),
    );
    expect(find.text('0750 111 2233'), findsOneWidget);
    expect(find.text('AZNE Company'), findsOneWidget);
    expect(find.text('Write your phone number in the transfer note.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const Key('pickReceipt')), findsNothing);
    expect(find.byKey(const Key('depositSubmit')), findsNothing);

    await tapAndSettle(tester, find.byKey(const Key('depositPaid')));
    expect(find.text('0750 111 2233'), findsNothing);
    await tapAndSettle(tester, find.byKey(const Key('depositSubmit')));
    expect(find.text('Enter the payment number'), findsOneWidget);
    expect(find.text('Enter the amount'), findsOneWidget);
    expect(find.text('Add a screenshot of the payment'), findsOneWidget);
    expect(wallet.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('depositAmount')), '0.5');
    await tapAndSettle(tester, find.byKey(const Key('depositSubmit')));
    expect(find.text(r'The smallest amount is $1.00'), findsOneWidget);

    // Back shows the number again and keeps what was typed.
    await tester.enterText(find.byKey(const Key('depositPaymentNumber')), 'FIB123');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('0750 111 2233'), findsOneWidget);
    expect(popped, isNull);
    await tapAndSettle(tester, find.byKey(const Key('depositPaid')));
    expect(find.text('FIB123'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('depositAmount')), '150.50');
    await tapAndSettle(tester, find.byKey(const Key('pickReceipt')));
    await tapAndSettle(tester, find.text('Choose from gallery'));
    expect(picks, 1);
    expect(find.text('Add a screenshot of the payment'), findsNothing);

    await tapAndSettle(tester, find.byKey(const Key('depositSubmit')));
    expect(wallet.calls['deposit'], {
      'amount': 150.5,
      'number': 'FIB123',
      'bytes': _png.length,
      'filename': 'shot.png',
      'note': '',
    });
    expect(popped, isTrue);
  });

  testWidgets('deposit shows the server reason in the user language', (tester) async {
    wallet.onDeposit = () => Future.error(apiError(409, {'code': 'payment_number_used'}));
    await pumpPage(
      tester,
      DepositPage(fib: _fib, picker: (_) async => (bytes: _png, name: 'r.png')),
      locale: const Locale('ar'),
    );
    await tapAndSettle(tester, find.byKey(const Key('depositPaid')));
    await tester.enterText(find.byKey(const Key('depositPaymentNumber')), '12345');
    await tester.enterText(find.byKey(const Key('depositAmount')), '100');
    await tapAndSettle(tester, find.byKey(const Key('pickReceipt')));
    await tapAndSettle(tester, find.text('اختيار من المعرض'));
    await tapAndSettle(tester, find.byKey(const Key('depositSubmit')));
    expect(find.text('أُرسل طلب إيداع بهذا الرقم من قبل.'), findsOneWidget);
    expect(popped, isNull);
  });

  testWidgets('deposit is closed while the admin has not opened it', (tester) async {
    await pumpPage(tester, DepositPage(fib: FibInfo.fromJson({'account': '', 'depositsOpen': true})));
    expect(find.text('Deposits are paused'), findsOneWidget);
    expect(find.byKey(const Key('depositPaid')), findsNothing);
    expect(find.byKey(const Key('depositSubmit')), findsNothing);
  });

  testWidgets('withdraw is capped at the available balance and needs an account', (tester) async {
    await pumpPage(tester, const WithdrawPage(withdrawable: 80.456, open: true));

    await tester.enterText(find.byKey(const Key('withdrawAmount')), '100');
    await tapAndSettle(tester, find.byKey(const Key('withdrawSubmit')));
    expect(find.text(r'You can withdraw up to $80.46'), findsOneWidget);
    expect(find.text('Enter your FIB account'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('withdrawMax')));
    expect(find.text('80.45'), findsOneWidget); // rounded down, never over

    await tester.enterText(find.byKey(const Key('withdrawAccount')), '0750 999 8877');
    await tapAndSettle(tester, find.byKey(const Key('withdrawSubmit')));
    expect(wallet.calls['withdraw'], {'amount': 80.45, 'account': '0750 999 8877', 'name': ''});
    expect(popped, isTrue);
  });

  testWidgets('wallet lists requests and opens the detail with the confirmed amount', (tester) async {
    wallet.overviewValue = WalletOverview.fromJson({
      'balance': 100,
      'effectiveBalance': 100,
      'withdrawable': 100,
      'onHold': 40,
      'fib': {'account': '0750 111 2233', 'depositsOpen': true, 'withdrawalsOpen': true},
      'requests': [
        {
          'id': 'w9', 'type': 'WITHDRAWAL', 'status': 'PENDING', 'requestedAmount': 40, 'amount': 40,
          'payoutAccount': '0750 999 8877', 'createdAt': '2026-12-06T11:00:00.000Z',
        },
        {
          'id': 'd9', 'type': 'DEPOSIT', 'status': 'APPROVED', 'requestedAmount': 150, 'amount': 140,
          'paymentNumber': 'FIB77', 'adminNote': 'Receipt showed 140', 'createdAt': '2026-12-06T10:00:00.000Z',
        },
      ],
    });
    await pumpPage(tester, const WalletPage());
    expect(find.text(r'$100.00'), findsNWidgets(2)); // balance and available
    expect(find.text(r'$40.00'), findsOneWidget); // on hold
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text(r'+$140.00'), findsOneWidget);

    await tapAndSettle(tester, find.text(r'+$140.00'));
    expect(find.text(r'$150.00'), findsOneWidget); // what the user wrote
    expect(find.text('Amount confirmed'), findsOneWidget);
    expect(find.text('Receipt showed 140'), findsOneWidget);
    expect(find.text('FIB77'), findsOneWidget);
    expect(find.text('Cancel request'), findsNothing); // already reviewed
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.text(r'−$40.00'));
    await tapAndSettle(tester, find.text('Cancel request'));
    await tapAndSettle(tester, find.text('Cancel request').last);
    expect(wallet.calls['cancel'], {'id': 'w9'});
  });

  test('reads the karat from a group name for the drawn bar', () {
    expect(karatOf('Gold 21K'), '21K');
    expect(karatOf('Gold 18 karat'), '18K');
    expect(karatOf('24'), '24K');
    expect(karatOf('Coins'), isNull);
  });

  group('gold prices', () {
    Finder inCard(String id, Finder f) => find.descendant(of: find.byKey(ValueKey('goldCard_$id')), matching: f);

    /// The price on a card: the figure, and the currency on a line of its own.
    void expectPrice(String id, String price, String currency) {
      expect(inCard(id, find.text(price)), findsOneWidget);
      expect(inCard(id, find.text(currency)), findsOneWidget);
    }

    Widget goldPage(GoldPricesDatasource data, {Stream<dynamic> Function(String event)? events}) =>
        GoldPricesPage(datasource: data, slides: NoSlides(), prefs: ProductPrefs(), currency: CurrencyPrefs(), events: events);

    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    testWidgets('show every price as a product card that names its group', (tester) async {
      await pumpPage(tester, goldPage(FakeGold()));

      expect(find.byKey(const ValueKey('goldTab_all')), findsOneWidget);
      expect(find.byKey(const ValueKey('goldTab_g1')), findsOneWidget);
      expect(find.byKey(const ValueKey('goldTab_g2')), findsOneWidget);
      expect(find.text('Updated 5 min ago'), findsOneWidget);
      expect(find.text('3 products'), findsOneWidget);

      // Each card names its group, since "Selling" alone says nothing.
      expect(inCard('i1', find.text('Gold 21K')), findsOneWidget);
      expect(inCard('i1', find.text('Selling')), findsOneWidget);
      expectPrice('i1', '1,250,000.00', 'IQD');
      expectPrice('i2', '1,235,000.50', 'IQD');
      // A price can be a piece of jewellery: nothing says what weight it is for.
      expect(find.textContaining('mithqal', findRichText: true), findsNothing);

      // No picture: a drawn bar stamped with the karat.
      expect(inCard('i1', find.byKey(const ValueKey('goldArt'))), findsOneWidget);
      expect(inCard('i1', find.text('21K')), findsOneWidget);
      // With a picture: the photo is used (the test network fails, so the art stands in).
      await tester.scrollUntilVisible(find.byKey(const ValueKey('goldCard_i3')), 200, scrollable: find.byType(Scrollable).first);
      expect(inCard('i3', find.byType(Image)), findsOneWidget);
      expect(find.textContaining('per piece', findRichText: true), findsNothing);
    });

    testWidgets('a group tab shows only that group, and All shows them all again', (tester) async {
      await pumpPage(tester, goldPage(FakeGold()));
      await tester.ensureVisible(find.byKey(const ValueKey('goldTab_g2')));
      await tester.tap(find.byKey(const ValueKey('goldTab_g2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('goldCard_i1')), findsNothing);
      expect(find.byKey(const ValueKey('goldCard_i3')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('goldTab_all')));
      await tester.tap(find.byKey(const ValueKey('goldTab_all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('goldCard_i1')), findsOneWidget);
    });

    testWidgets('a card opens the product sheet, which links to the rest of its group', (tester) async {
      await pumpPage(tester, goldPage(FakeGold()));
      await tester.tap(find.byKey(const ValueKey('goldCard_i1')));
      await tester.pumpAndSettle();

      final sheet = find.byKey(const ValueKey('goldSheet'));
      Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);
      expect(inSheet(find.text('Selling')), findsOneWidget);
      expect(inSheet(find.text('Price')), findsOneWidget);
      expect(inSheet(find.text('1,250,000.00 IQD', findRichText: true)), findsOneWidget);
      expect(inSheet(find.textContaining('mithqal', findRichText: true)), findsNothing);
      expect(inSheet(find.text('More products')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('goldMore_i2')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('Buying')), findsOneWidget);
      expect(inSheet(find.text('1,235,000.50 IQD', findRichText: true)), findsOneWidget);
    });

    testWidgets('in Arabic, names are translated and prices stay left to right', (tester) async {
      await pumpPage(tester, goldPage(FakeGold()), locale: const Locale('ar'));
      expect(inCard('i1', find.text('ذهب عيار 21')), findsOneWidget);
      expect(inCard('i1', find.text('بيع')), findsOneWidget);
      expect(find.textContaining('مثقال', findRichText: true), findsNothing);
      expectPrice('i1', '1,250,000.00', 'IQD');
      expect(find.byKey(const ValueKey('goldTab_g2')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('goldTab_g2')), matching: find.text('Coins')), findsOneWidget); // no Arabic name
      expect(find.text('الكل'), findsOneWidget);
      expect(find.text('3 منتجات'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('goldTab_g1')));
      await tester.tap(find.byKey(const ValueKey('goldTab_g1')));
      await tester.pumpAndSettle();
      expect(find.text('منتجان'), findsOneWidget); // the dual, not "2 منتجات"
    });

    group('live prices', () {
      late Map<String, StreamController<dynamic>> server;
      setUp(() => server = {for (final name in ['gold:updated', 'gold:prices', 'connected', 'online:count']) name: StreamController.broadcast()});

      Future<LiveGold> open(WidgetTester tester, {Locale locale = const Locale('en')}) async {
        final gold = LiveGold();
        await pumpPage(tester, goldPage(gold, events: (name) => server[name]!.stream), locale: locale);
        return gold;
      }

      Future<void> tick(WidgetTester tester, Object? event) async {
        server['gold:prices']!.add(event);
        await tester.pump();
        await tester.pump();
      }

      Map<String, dynamic> prices(Map<String, num> p) => {
            'at': '2026-12-21T10:00:00.000Z',
            'prices': [for (final e in p.entries) {'id': e.key, 'price': e.value}],
          };
      Finder text(String s) => find.text(s, findRichText: true);
      Finder live(String id) => find.byKey(ValueKey('goldLive_$id'));

      testWidgets('move on the card and in the open sheet without a reload', (tester) async {
        final gold = await open(tester);
        expectPrice('ring', '2,000.00', 'USD');
        expect(inCard('ring', live('ring')), findsOneWidget);
        expect(live('fixed'), findsNothing);
        expect(find.text('Live prices'), findsOneWidget);

        await tick(tester, prices({'ring': 2010.55, 'gone': 5}));
        expectPrice('ring', '2,010.55', 'USD');
        expectPrice('fixed', '500.00', 'USD');

        await tester.tap(find.byKey(const ValueKey('goldCard_ring')));
        await tester.pumpAndSettle();
        final sheet = find.byKey(const ValueKey('goldSheet'));
        expect(find.descendant(of: sheet, matching: text('2,010.55 USD')), findsOneWidget);
        await tick(tester, prices({'ring': 2011}));
        expect(find.descendant(of: sheet, matching: text('2,011.00 USD')), findsOneWidget);
        expect(find.text('Live price: it moves with the market'), findsOneWidget);
        expect(gold.loads, 1);
      });

      testWidgets('keep the last price but stop saying live when the server goes quiet', (tester) async {
        await open(tester);
        await tick(tester, prices({'ring': 2010}));
        await tester.pump(const Duration(seconds: 20));
        await tick(tester, prices({'ring': 2010})); // repeated: still live
        await tester.pump(const Duration(seconds: 20));
        expect(live('ring'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        expect(live('ring'), findsNothing);
        expect(find.text('Live prices'), findsNothing);
        expect(find.textContaining('Updated'), findsOneWidget);
        expectPrice('ring', '2,010.00', 'USD');

        await tick(tester, prices({'ring': 2020}));
        expect(live('ring'), findsOneWidget);
      });

      testWidgets('an item the admin makes fixed drops its live price', (tester) async {
        final gold = await open(tester);
        await tick(tester, prices({'ring': 2010}));
        gold.ring = {'price': 1999, 'isLive': false};
        server['gold:updated']!.add(null);
        await tester.pumpAndSettle();
        expectPrice('ring', '1,999.00', 'USD');
        expect(live('ring'), findsNothing);
        expect(gold.loads, 2);
      });

      testWidgets('each product shows its own currency, also in the open sheet', (tester) async {
        final gold = await open(tester);
        gold.ring = {'price': 5250000, 'isLive': true, 'currency': 'IQD'};
        server['gold:updated']!.add(null);
        await tester.pumpAndSettle();
        expectPrice('ring', '5,250,000.00', 'IQD');
        expectPrice('fixed', '500.00', 'USD'); // none of its own: the page's

        // Opened from the other product: each row keeps its own currency.
        await tester.tap(find.byKey(const ValueKey('goldCard_fixed')));
        await tester.pumpAndSettle();
        Finder inSheet(Finder f) => find.descendant(of: find.byKey(const ValueKey('goldSheet')), matching: f);
        expect(inSheet(text('500.00 USD')), findsOneWidget);
        expect(inSheet(text('5,250,000.00 IQD')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('goldMore_ring')));
        await tester.pumpAndSettle();
        expect(inSheet(text('5,250,000.00 IQD')), findsOneWidget);
        expect(inSheet(text('500.00 USD')), findsOneWidget);

        // The admin changes it while the sheet is open.
        gold.ring = {'price': 4000, 'isLive': true, 'currency': 'USD'};
        server['gold:updated']!.add(null);
        await tester.pumpAndSettle();
        expect(inSheet(text('4,000.00 USD')), findsOneWidget);
        await tick(tester, prices({'ring': 4001}));
        expect(inSheet(text('4,001.00 USD')), findsOneWidget);
      });

      testWidgets('load again when the connection comes back', (tester) async {
        final gold = await open(tester);
        gold.ring = {'price': 3000000, 'isLive': true, 'currency': 'IQD'};
        server['connected']!.add(null);
        await tester.pumpAndSettle();
        expectPrice('ring', '3,000,000.00', 'IQD');
      });

      testWidgets('load again when the app comes back', (tester) async {
        final gold = await open(tester);
        for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        gold.ring = {'price': 2100, 'isLive': true};
        for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await tester.pumpAndSettle();
        expectPrice('ring', '2,100.00', 'USD');
      });

      testWidgets('ignore events that make no sense', (tester) async {
        await open(tester);
        for (final bad in [null, 'x', 5, <String, dynamic>{}, {'prices': 'x'}, {'prices': [null, 5, {'id': 'ring', 'price': 'x'}]}]) {
          await tick(tester, bad);
        }
        expect(tester.takeException(), isNull);
        expectPrice('ring', '2,000.00', 'USD');
      });

      testWidgets('fit in Arabic with large text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester, locale: const Locale('ar'));
        await tick(tester, prices({'ring': 123456789.55}));
        expect(tester.takeException(), isNull);
        expect(find.text('أسعار مباشرة'), findsOneWidget);
        expectPrice('ring', '123,456,789.55', 'USD');
      });
    });

    testWidgets('render in the light theme too', (tester) async {
      await pumpPage(tester, goldPage(FakeGold()), theme: AppTheme.lightTheme);
      expect(tester.takeException(), isNull);
      expect(inCard('i1', find.byKey(const ValueKey('goldArt'))), findsOneWidget);
    });
  });
}
