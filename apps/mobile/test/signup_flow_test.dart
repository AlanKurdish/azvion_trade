import 'package:azin_forex/core/di/injection.dart';
import 'package:azin_forex/core/theme/app_theme.dart';
import 'package:azin_forex/core/widgets/app_widgets.dart';
import 'package:azin_forex/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:azin_forex/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:azin_forex/features/auth/presentation/pages/signup_otp_page.dart';
import 'package:azin_forex/features/auth/presentation/pages/signup_phone_page.dart';
import 'package:azin_forex/features/auth/presentation/pages/signup_profile_page.dart';
import 'package:azin_forex/features/auth/presentation/signup_support.dart';
import 'package:azin_forex/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records calls; each answer can be swapped per test.
class FakeAuthDatasource implements AuthRemoteDatasource {
  final calls = <String, Map<String, dynamic>>{};
  Future<Map<String, dynamic>> Function()? onRequestOtp;
  Future<Map<String, dynamic>> Function()? onVerifyOtp;
  Future<Map<String, dynamic>> Function()? onRegister;

  @override
  Future<Map<String, dynamic>> requestOtp(String phone, {String? language}) {
    calls['requestOtp'] = {'phone': phone, 'language': language};
    return onRequestOtp?.call() ?? Future.value({'status': 'sent', 'phone': phone, 'resend_in': 60});
  }

  @override
  Future<Map<String, dynamic>> verifyOtp(String phone, String code) {
    calls['verifyOtp'] = {'phone': phone, 'code': code};
    return onVerifyOtp?.call() ?? Future.value({'status': 'verified', 'phone': phone});
  }

  @override
  Future<Map<String, dynamic>> register({
    required String phone,
    required String firstName,
    required String lastName,
    required String gender,
    required int age,
    required String password,
    required String passwordConfirmation,
    String? language,
  }) {
    calls['register'] = {
      'phone': phone,
      'firstName': firstName,
      'lastName': lastName,
      'gender': gender,
      'age': age,
      'password': password,
    };
    return onRegister?.call() ??
        Future.value({
          'accessToken': 'a',
          'refreshToken': 'r',
          'user': {'id': '1', 'phone': phone, 'firstName': firstName, 'role': 'USER'},
        });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAuthBloc extends Bloc<AuthEvent, AuthState> implements AuthBloc {
  AuthSessionStarted? started;
  FakeAuthBloc() : super(AuthUnauthenticated()) {
    on<AuthSessionStarted>((event, emit) => started = event);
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

void main() {
  late FakeAuthDatasource ds;
  late FakeAuthBloc bloc;

  setUp(() async {
    await sl.reset();
    ds = FakeAuthDatasource();
    bloc = FakeAuthBloc();
    sl.registerSingleton<AuthRemoteDatasource>(ds);
  });

  tearDown(() => bloc.close());

  Future<void> pumpPage(WidgetTester tester, Widget page, {Locale locale = const Locale('en'), bool dark = true}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BlocProvider<AuthBloc>.value(
      value: bloc,
      child: MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => openSignup(context, page), child: const Text('start')),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle(); // localizations load asynchronously
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  /// Tear the tree down so page timers are cancelled before the test ends.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
  }

  group('phone number helpers', () {
    test('normalizes the spellings the server accepts', () {
      for (final input in ['07501110001', '7501110001', '+964 750 111 0001', '00964-750-111-0001', '٠٧٥٠١١١٠٠٠١']) {
        expect(normalizeIraqiPhone(input), '+9647501110001', reason: input);
      }
      expect(normalizeIraqiPhone('12345'), isNull);
      expect(normalizeIraqiPhone('+1 202 555 0100'), isNull);
      expect(formatIraqiPhone('+9647501110001'), '+964 750 111 0001');
    });
  });

  testWidgets('step 1 rejects a bad number and sends a good one as +964', (tester) async {
    await pumpPage(tester, const SignupPhonePage());
    expect(find.text('Step 1 of 3'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '12345');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Enter an Iraqi mobile number: 07XX XXX XXXX.'), findsOneWidget);
    expect(ds.calls.containsKey('requestOtp'), isFalse);

    // Not Iraqi mobiles: a Saudi number and an Iraqi landline.
    for (final number in ['+966 50 123 4567', '+964 66 123 4567']) {
      await tester.enterText(find.byType(TextField), number);
      await tester.tap(find.text('Send code'));
      await tester.pump();
      expect(ds.calls.containsKey('requestOtp'), isFalse, reason: number);
    }

    // A pasted international number fits the field.
    await tester.enterText(find.byType(TextField), '+964 750 111 0001');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(ds.calls['requestOtp']!['phone'], '+9647501110001');
    expect(ds.calls['requestOtp']!['language'], 'en');
    expect(find.text('Enter the code'), findsOneWidget);
    expect(tester.widget<OtpCodeField>(find.byType(OtpCodeField)).length, 6);
    await finish(tester);
  });

  testWidgets('test code: the server asks for 4 digits and 0000 goes through', (tester) async {
    ds.onRequestOtp = () => Future.value({'status': 'sent', 'resend_in': 60, 'code_length': 4});
    await pumpPage(tester, const SignupPhonePage());
    await tester.enterText(find.byType(TextField), '0750 111 0001');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(tester.widget<OtpCodeField>(find.byType(OtpCodeField)).length, 4);

    final input = find.descendant(of: find.byType(OtpCodeField), matching: find.byType(TextField));
    await tester.enterText(input, '0000');
    await tester.pumpAndSettle();
    expect(ds.calls['verifyOtp'], {'phone': '+9647501110001', 'code': '0000'});
    expect(find.text('Tell us about you'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('step 1 shows "already has an account" from the server', (tester) async {
    ds.onRequestOtp = () => Future.error(apiError(409, {'statusCode': 409, 'code': 'phone_taken', 'message': 'x'}));
    await pumpPage(tester, const SignupPhonePage());
    await tester.enterText(find.byType(TextField), '0750 111 0001');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(find.text('This number already has an account. Sign in instead.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('step 2 verifies on the sixth digit and shows tries left', (tester) async {
    ds.onVerifyOtp = () =>
        Future.error(apiError(422, {'statusCode': 422, 'code': 'otp_invalid', 'message': 'x', 'attempts_left': 4}));
    await pumpPage(tester, const SignupOtpPage(phone: '+9647501110001'));
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.text('Resend in 1:00'), findsOneWidget);

    final input = find.descendant(of: find.byType(OtpCodeField), matching: find.byType(TextField));
    await tester.enterText(input, '123456');
    await tester.pumpAndSettle();
    expect(ds.calls['verifyOtp'], {'phone': '+9647501110001', 'code': '123456'});
    expect(find.text('The code is incorrect. 4 tries left.'), findsOneWidget);

    // Typing again clears the error; a right code moves on to step 3.
    ds.onVerifyOtp = null;
    await tester.enterText(input, '6');
    await tester.pump();
    expect(find.text('The code is incorrect. 4 tries left.'), findsNothing);
    await tester.enterText(input, '654321');
    await tester.pumpAndSettle();
    expect(find.text('Tell us about you'), findsOneWidget);

    // The resend countdown runs down to a button.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('Resend code'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('step 3 validates, then creates the account and signs in', (tester) async {
    await pumpPage(tester, const SignupProfilePage(phone: '+9647501110001'));
    expect(find.text('Step 3 of 3'), findsOneWidget);
    expect(find.text('+964 750 111 0001 verified'), findsOneWidget);

    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your first name'), findsOneWidget);
    expect(find.text('Enter your last name'), findsOneWidget);
    expect(find.text('Enter your age'), findsOneWidget);
    expect(find.text('At least 8 characters'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget); // gender
    expect(ds.calls.containsKey('register'), isFalse);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '  Sara ');
    await tester.enterText(fields.at(1), ' Ahmed   Ali ');
    await tester.enterText(fields.at(2), '17');
    await tester.enterText(fields.at(3), 'secret123');
    await tester.enterText(fields.at(4), 'secret124');
    await tester.ensureVisible(find.text('Female')); // the form scrolled to the focused field
    await tester.pumpAndSettle();
    await tester.tap(find.text('Female'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('You must be 18 or older'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(ds.calls.containsKey('register'), isFalse);

    await tester.enterText(fields.at(2), '٣٠');
    await tester.enterText(fields.at(4), 'secret123');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(ds.calls['register'], {
      'phone': '+9647501110001',
      'firstName': 'Sara',
      'lastName': 'Ahmed Ali',
      'gender': 'female',
      'age': 30,
      'password': 'secret123',
    });
    expect(bloc.started, isNotNull);
    expect(bloc.started!.user!['phone'], '+9647501110001');
    expect(find.text('start'), findsOneWidget, reason: 'signup screens are closed');
    await finish(tester);
  });

  testWidgets('step 3 renders in Kurdish, light mode', (tester) async {
    await pumpPage(tester, const SignupProfilePage(phone: '+9647501110001'), locale: const Locale('ckb'), dark: false);
    expect(find.text('دەربارەی خۆت پێمان بڵێ'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });
}
