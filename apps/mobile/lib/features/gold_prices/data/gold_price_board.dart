import 'dart:async';
import 'package:flutter/foundation.dart';
import 'gold_prices_datasource.dart';

/// The newest price of every item on the page: as loaded, then as the server streams the ones
/// that follow the live gold or silver price (`gold:prices`, about once a second).
class GoldPriceBoard extends ChangeNotifier {
  GoldPriceBoard({this.silentAfter = const Duration(seconds: 25)});

  /// The server repeats live prices every 10 seconds, moved or not. Without news for this long
  /// they are not live any more; the last ones stay on screen.
  final Duration silentAfter;

  final _prices = <String, double>{};
  final _currencies = <String, String>{};
  Set<String> _live = const {};
  DateTime? _heardAt;
  Timer? _silence;

  double priceOf(GoldPriceItem item) => _prices[item.id] ?? item.price;

  /// Changes together with the price, also for an item whose sheet was already open.
  String currencyOf(GoldPriceItem item) => _currencies[item.id] ?? item.currency;
  bool isLive(String id) => _live.contains(id);
  bool get anyLive => _live.isNotEmpty;

  /// When a live price last arrived, or null when none did.
  DateTime? get heardAt => _heardAt;

  /// A freshly loaded page replaces everything known so far.
  void load(GoldPricesData page) {
    final items = page.groups.expand((g) => g.items).toList();
    _prices
      ..clear()
      ..addEntries(items.map((i) => MapEntry(i.id, i.price)));
    _currencies
      ..clear()
      ..addEntries(items.map((i) => MapEntry(i.id, i.currency)));
    _setLive({for (final i in items) if (i.isLive) i.id});
  }

  /// One `gold:prices` event: { at, prices: [{ id, price }] } with every live item.
  void receive(dynamic event) {
    final list = event is Map ? event['prices'] : null;
    if (list is! List) return;
    final live = <String>{};
    for (final e in list) {
      if (e is! Map) continue;
      final id = '${e['id']}';
      final price = e['price'];
      // Items that are not on the page come with the next load.
      if (price is! num || !_prices.containsKey(id)) continue;
      _prices[id] = price.toDouble();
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
    super.dispose();
  }
}
