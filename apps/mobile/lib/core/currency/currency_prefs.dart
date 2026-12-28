import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What prices can be shown in.
enum PriceCurrency {
  usd('USD'),
  iqd('IQD');

  const PriceCurrency(this.code);
  final String code;
}

/// Whether this phone shows prices in dollars or in dinars, and the admin's rate between them.
/// The choice is kept on the phone, so it works without signing in and stays after signing out.
///
/// Only for prices: the balance, trades and payments are kept in dollars, and shown as they are.
class CurrencyPrefs extends ChangeNotifier {
  /// [prices]: the server's `price:update` events, each of which carries the rate.
  CurrencyPrefs({Stream<dynamic>? prices, FlutterSecureStorage storage = const FlutterSecureStorage()})
    : _storage = storage {
    ready = _read();
    _prices = prices?.listen((price) => heard(price is Map ? price['usdToIqd'] : null));
  }

  static const _key = 'price_currency';

  final FlutterSecureStorage _storage;
  StreamSubscription<dynamic>? _prices;

  /// Done once the saved choice is read.
  late final Future<void> ready;

  PriceCurrency? _chosen;
  double? _rate;

  /// What the user picked; null until they do, and while there is no rate.
  PriceCurrency? get chosen => available ? _chosen : null;

  /// The rate is known. An older server does not send it, and then there is nothing to choose.
  bool get available => _rate != null;

  PriceCurrency get shown => chosen ?? PriceCurrency.usd;

  /// The rate that came with a price or with the products: the dinars for 1 dollar.
  void heard(Object? usdToIqd) {
    if (usdToIqd is! num || !(usdToIqd > 0) || !usdToIqd.isFinite || usdToIqd == _rate) return;
    _rate = usdToIqd.toDouble();
    notifyListeners();
  }

  Future<void> choose(PriceCurrency currency) async {
    await ready; // or the saved one would replace this change
    if (currency == _chosen) return;
    _chosen = currency;
    notifyListeners();
    try {
      await _storage.write(key: _key, value: currency.name);
    } catch (e) {
      debugPrint('$_key could not be saved: $e'); // it stays until the app is closed
    }
  }

  /// A price of [usd] dollars, which the server gave as [iqd] dinars, with a [fee] in dollars on it,
  /// in the currency that is shown.
  double amount(double usd, {double? iqd, double fee = 0}) {
    final rate = _rate;
    if (rate == null || shown == PriceCurrency.usd) return usd + fee;
    return (iqd ?? usd * rate) + fee * rate;
  }

  Future<void> _read() async {
    try {
      final saved = await _storage.read(key: _key);
      _chosen = PriceCurrency.values.where((c) => c.name == saved).firstOrNull;
    } catch (e) {
      debugPrint('$_key could not be read: $e');
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _prices?.cancel();
    super.dispose();
  }
}
