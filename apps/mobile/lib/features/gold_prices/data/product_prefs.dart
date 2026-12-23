import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// How this phone shows the products: the favorites, and two or three columns.
/// Kept on the phone, so it works without signing in and stays after signing out.
class ProductPrefs extends ChangeNotifier {
  ProductPrefs([this._storage = const FlutterSecureStorage()]) {
    ready = _read();
  }

  static const _favoritesKey = 'product_favorites';
  static const _columnsKey = 'product_columns';

  final FlutterSecureStorage _storage;

  /// Done once the saved values are read.
  late final Future<void> ready;

  Set<String> _favorites = {};
  int _columns = 3;

  /// Products that are off the page right now stay in it: they come back as favorites.
  bool isFavorite(String id) => _favorites.contains(id);
  bool get hasFavorites => _favorites.isNotEmpty;

  /// 2 or 3 on a phone; wider screens fit more.
  int get columns => _columns;

  Future<void> toggleFavorite(String id) async {
    await ready; // or the saved ones would replace this change
    _favorites = _favorites.contains(id) ? ({..._favorites}..remove(id)) : {..._favorites, id};
    notifyListeners();
    await _write(_favoritesKey, jsonEncode(_favorites.toList()));
  }

  Future<void> setColumns(int columns) async {
    await ready;
    if (columns == _columns) return;
    _columns = columns;
    notifyListeners();
    await _write(_columnsKey, '$columns');
  }

  Future<void> _read() async {
    try {
      final saved = await _storage.read(key: _favoritesKey);
      if (saved != null) _favorites = {for (final id in jsonDecode(saved) as List) '$id'};
    } catch (e) {
      debugPrint('Saved favorites could not be read: $e');
    }
    try {
      if (await _storage.read(key: _columnsKey) == '2') _columns = 2;
    } catch (e) {
      debugPrint('Saved columns could not be read: $e');
    }
    notifyListeners();
  }

  /// The change stays on screen even when the phone cannot save it.
  Future<void> _write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      debugPrint('$key could not be saved: $e');
    }
  }
}
