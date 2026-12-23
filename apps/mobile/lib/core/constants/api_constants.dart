class ApiConstants {
  // Defaults to production. Override for local testing with e.g.:
  //   flutter run --dart-define=API_HOST=http://10.0.2.2:3000
  // (10.0.2.2 is the host machine's localhost as seen from the Android emulator.)
  static const String _baseHost = String.fromEnvironment(
    'API_HOST',
    defaultValue: 'https://azne-app.com',
  );

  static String get host => _baseHost;
  static String get baseUrl => '$_baseHost/api';
  static String get wsUrl => '$_baseHost/ws';

  /// The full address of a file the server gives as /uploads/...
  static String absoluteUrl(String url) => url.startsWith('http') ? url : '$_baseHost$url';

  // Auth
  static const String login = '/auth/login';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';

  // Phone signup with an SMS code
  static const String phoneRequestOtp = '/auth/phone/request-otp';
  static const String phoneVerifyOtp = '/auth/phone/verify-otp';
  static const String phoneRegister = '/auth/phone/register';

  // Users
  static const String profile = '/users/me';

  // Symbols
  static const String symbols = '/symbols';

  // Symbol Categories
  static const String symbolCategories = '/symbol-categories';

  // Trades
  static const String openTrade = '/trades/open';
  static String closeTrade(String id) => '/trades/$id/close';
  static const String openTrades = '/trades/open';
  static const String tradeHistory = '/trades/history';
  static const String dashboard = '/trades/dashboard';

  // Balance
  static const String balance = '/balances/me';

  // Settings
  static const String privacyPolicy = '/settings/privacy-policy';
  /// Released version per store, force update, maintenance (see AppConfig).
  static const String appConfig = '/settings/app-config';

  // Slideshow
  static const String slideshow = '/slideshow';

  // Debit cards
  static const String debitCards = '/debit-cards';
  static const String myDebitCards = '/debit-cards/mine';
  static String buyDebitCard(String id) => '/debit-cards/$id/buy';

  // Subscription
  static const String subscriptionStatus = '/subscription/status';
  static const String subscriptionBuy = '/subscription/buy';

  // Blog
  static const String blog = '/blog';

  // Wallet: deposits by FIB transfer and withdrawals
  static const String wallet = '/wallet';
  static const String walletDeposits = '/wallet/deposits';
  static const String walletWithdrawals = '/wallet/withdrawals';
  static String walletCancel(String id) => '/wallet/requests/$id/cancel';
  static String walletReceipt(String id) => '/wallet/requests/$id/receipt';

  // Gold prices set by the admin
  static const String goldPrices = '/gold-prices';
}
