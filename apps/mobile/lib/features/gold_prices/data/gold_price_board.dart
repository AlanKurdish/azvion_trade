import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../core/currency/currency_prefs.dart';
import 'gold_prices_datasource.dart';

/// The newest price of every item on the page: as loaded, then as the server streams the ones
/// that follow the live gold or silver price (`gold:prices`, about once a second).
/// Until the user chooses dollars or dinars, each price is in the currency the admin set it in.
class GoldPriceBoard extends ChangeNotifier {
  GoldPriceBoard({required this.currency, this.silentAfter = const Duration(seconds: 25)}) {
    currency.addListener(notifyListeners);
  }

  final CurrencyPrefs currency;

  /// The server repeats live prices every 10 seconds, moved or not. Without news for this long
  /// they are not live any more; the last ones stay on screen.
  final Duration silentAfter;

  final _prices = <String, _ItemPrice>{};
  Set<String> _live = const {};
  DateTime? _heardAt;
  Timer? _silence;

  /// The price of [item] now and what it is in, also for an item whose sheet was already open.
  (double, String) priceOf(GoldPriceItem item) {
    final now = _prices[item.id] ?? _ItemPrice.of(item);
    final chosen = currency.chosen;
    final price = switch (chosen) {
      null => null,
      PriceCurrency.usd => now.usd,
      PriceCurrency.iqd => now.iqd,
    };
    return price == null ? (now.own, now.currency) : (price, chosen!.code);
  }

  /// What the prices are in: the chosen currency, or before that the one they all share, if they do.
  PriceCurrency? get shown {
    final own = {for (final price in _prices.values) price.currency};
    return currency.chosen ?? PriceCurrency.values.where((c) => own.length == 1 && own.first == c.code).firstOrNull;
  }

  bool isLive(String id) => _live.contains(id);
  bool get anyLive => _live.isNotEmpty;

  /// When a live price last arrived, or null when none did.
  DateTime? get heardAt => _heardAt;

  /// A freshly loaded page replaces everything known so far.
  void load(GoldPricesData page) {
    final items = page.groups.expand((g) => g.items).toList();
    _prices
      ..clear()
      ..addEntries(items.map((i) => MapEntry(i.id, _ItemPrice.of(i))));
    _setLive({for (final i in items) if (i.isLive) i.id});
  }

  /// One `gold:prices` event: { at, prices: [{ id, price, priceUsd, priceIqd }] } with every live item.
  void receive(dynamic event) {
    final list = event is Map ? event['prices'] : null;
    if (list is! List) return;
    final live = <String>{};
    for (final e in list) {
      if (e is! Map) continue;
      final id = '${e['id']}';
      final price = e['price'];
      // Items that are not on the page come with the next load.
      final before = _prices[id];
      if (price is! num || before == null) continue;
      _prices[id] = _ItemPrice(
        price.toDouble(),
        before.currency,
        usd: (e['priceUsd'] as num?)?.toDouble(),
        iqd: (e['priceIqd'] as num?)?.toDouble(),
      );
      live.add(id);
    }
    _setLive(live);
  }

  void _setLive(Set<String> live) {
    _live = live;
    _silence?.cancel();
    if (live.isNotEmpty) {
      _heardAt = DateTime.now();
      _silence = Timer(silentAfter, () {
        _live = const {};
        notifyListeners();
      });
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _silence?.cancel();
    currency.removeListener(notifyListeners);
    super.dispose();
  }
}

/// A price as the admin set it, and in both currencies where the server could convert it.
class _ItemPrice {
  const _ItemPrice(this.own, this.currency, {this.usd, this.iqd});
  _ItemPrice.of(GoldPriceItem item) : this(item.price, item.currency, usd: item.priceUsd, iqd: item.priceIqd);

  final double own;
  final String currency;
  final double? usd;
  final double? iqd;
}
