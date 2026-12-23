import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/features/debit_cards/presentation/debit_cards_page.dart';
import 'package:azin_forex/features/profile/presentation/pages/profile_page.dart';
import 'package:azin_forex/features/wallet/presentation/wallet_page.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  late FakeServer server;
  late FakeSocket socket;

  Map<String, dynamic> profile(Object? amount) => {
    'id': 'u1',
    'firstName': 'Test',
    'lastName': 'User',
    'phone': '+9647501110001',
    'balance': amount == null ? null : {'amount': amount},
  };

  Map<String, dynamic> card({Duration left = const Duration(hours: 5, minutes: 30), Object bonus = '100'}) => {
    'debitCard': {'nameEn': 'Gold card', 'nameAr': 'بطاقة ذهبية', 'nameCkb': 'کارتی زێڕین'},
    'bonusAmount': bonus,
    'percentage': '10',
    'expiresAt': DateTime.now().add(left).toIso8601String(),
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await sl.reset();
    initDependencies();
    sl.allowReassignment = true;
    server = FakeServer({
      '/users/me': profile('1250.5'),
      '/debit-cards/mine': <Object>[],
      '/trades/dashboard': {
        'monthlyPnl': -24.6,
        'balance': 1250.5,
        'openTradesCount': 3,
        'closedTradesCount': 12,
        'monthlyCommission': 5,
      },
    });
    sl.registerSingleton<ApiClient>(server.client());
    sl.registerSingleton<WebSocketClient>(socket = FakeSocket());
  });

  Future<void> open(WidgetTester tester, {Locale locale = const Locale('en'), Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: const ProfilePage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the balance is on the profile, with deposit and withdraw', (tester) async {
    await open(tester);
    expect(find.text(r'$1,250.50'), findsOneWidget);
    expect(find.textContaining('Bonus from cards'), findsNothing);

    await tester.tap(find.text('Deposit'));
    await tester.pumpAndSettle();
    expect(tester.widget<WalletPage>(find.byType(WalletPage)).startWith, WalletAction.deposit);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(tester.widget<WalletPage>(find.byType(WalletPage)).startWith, WalletAction.withdraw);
  });

  testWidgets('someone without a balance yet sees zero and can still deposit', (tester) async {
    server.answers['/users/me'] = profile(null);
    await open(tester);
    expect(find.text(r'$0.00'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
  });

  testWidgets('the debit cards are there, and their bonus counts in the balance', (tester) async {
    server.answers['/debit-cards/mine'] = [card()];
    await open(tester);
    expect(find.text(r'$1,350.50'), findsOneWidget);
    expect(find.text(r'Bonus from cards: +$100.00'), findsOneWidget);
    expect(find.text('Gold card'), findsOneWidget);
    expect(find.text('No active debit cards'), findsNothing);
  });

  testWidgets('a card bought from here shows up on coming back', (tester) async {
    await open(tester);
    expect(find.text('No active debit cards'), findsOneWidget);
    await tester.ensureVisible(find.text('Buy Card'));
    await tester.tap(find.text('Buy Card'));
    await tester.pumpAndSettle();
    expect(find.byType(DebitCardsPage), findsOneWidget);
    server.answers['/debit-cards/mine'] = [card()];
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Gold card'), findsOneWidget);
    expect(find.text(r'$1,350.50'), findsOneWidget);
  });

  testWidgets('a card that ran out while the page is open no longer counts', (tester) async {
    server.answers['/debit-cards/mine'] = [card(left: const Duration(seconds: -1))];
    await open(tester);
    expect(find.text('Gold card'), findsNothing);
    expect(find.text(r'$1,250.50'), findsOneWidget);
  });

  testWidgets("this month's figures are there, and the balance does not wait for them", (tester) async {
    await open(tester);
    expect(find.text(r'-$24.60'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);

    server.answers.remove('/trades/dashboard');
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text(r'$1,250.50'), findsOneWidget);
    expect(find.text('12'), findsNothing);
  });

  testWidgets('a new balance is shown without leaving the page', (tester) async {
    await open(tester);
    server.answers['/users/me'] = profile('2000');
    server.answers['/debit-cards/mine'] = [card(bonus: '50')];
    socket.send('balance:updated', {'balance': 2000});
    await tester.pumpAndSettle();
    expect(find.text(r'$2,050.00'), findsOneWidget);
  });

  testWidgets('a profile that could not load can be tried again', (tester) async {
    server.answers.remove('/users/me');
    await open(tester);
    expect(find.text('Deposit'), findsNothing);
    server.answers['/users/me'] = profile('10');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text(r'$10.00'), findsOneWidget);
  });

  for (final locale in ['en', 'ar', 'ckb']) {
    testWidgets('fits a small phone with large text ($locale)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      server.answers['/users/me'] = profile('123456789.55');
      server.answers['/debit-cards/mine'] = [card()];
      await open(tester, locale: Locale(locale), size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(find.text(r'$123,456,889.55'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
