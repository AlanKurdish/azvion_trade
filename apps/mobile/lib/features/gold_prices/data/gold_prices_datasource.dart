import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
String? _text(Object? v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

/// A name the admin typed in up to three languages; English is always there.
class LocalizedName {
  const LocalizedName(this.en, this.ar, this.ckb);
  final String en;
  final String? ar;
  final String? ckb;

  String of(String languageCode) => switch (languageCode) {
        'ar' => ar ?? en,
        'ckb' || 'ku' => ckb ?? en,
        _ => en,
      };

  factory LocalizedName.fromJson(Map<String, dynamic> j) =>
      LocalizedName('${j['nameEn'] ?? ''}', _text(j['nameAr']), _text(j['nameCkb']));
}

class GoldPriceItem {
  GoldPriceItem({required this.id, required this.name, required this.price, this.imageUrl, this.updatedAt});
  final String id;
  final LocalizedName name;
  final double price;

  /// The product picture the admin uploaded, as the server gives it (usually /uploads/gold/...).
  final String? imageUrl;
  final DateTime? updatedAt;

  factory GoldPriceItem.fromJson(Map<String, dynamic> j) => GoldPriceItem(
        id: '${j['id']}',
        name: LocalizedName.fromJson(j),
        price: _num(j['price']),
        imageUrl: _text(j['imageUrl']),
        updatedAt: DateTime.tryParse('${j['updatedAt']}')?.toLocal(),
      );
}

/// GRAM, MITHQAL, OUNCE, KG or PIECE: what one price is for.
class GoldPriceGroup {
  GoldPriceGroup({required this.id, required this.name, required this.unit, required this.items});
  final String id;
  final LocalizedName name;
  final String unit;
  final List<GoldPriceItem> items;

  factory GoldPriceGroup.fromJson(Map<String, dynamic> j) => GoldPriceGroup(
        id: '${j['id']}',
        name: LocalizedName.fromJson(j),
        unit: '${j['unit'] ?? 'GRAM'}',
        items: ((j['items'] as List?) ?? const [])
            .map((e) => GoldPriceItem.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class GoldPricesData {
  GoldPricesData({required this.imageUrl, required this.currency, required this.updatedAt, required this.groups});
  final String? imageUrl;
  final String currency;
  final DateTime? updatedAt;
  final List<GoldPriceGroup> groups;

  factory GoldPricesData.fromJson(Map<String, dynamic> j) => GoldPricesData(
        imageUrl: _text(j['imageUrl']),
        currency: _text(j['currency']) ?? 'IQD',
        updatedAt: j['updatedAt'] == null ? null : DateTime.tryParse('${j['updatedAt']}')?.toLocal(),
        groups: ((j['groups'] as List?) ?? const [])
            .map((e) => GoldPriceGroup.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// The gold prices page the admin fills in (public, no sign-in needed).
class GoldPricesDatasource {
  GoldPricesDatasource(this._api);
  final ApiClient _api;

  Future<GoldPricesData> load() async {
    final res = await _api.dio.get(ApiConstants.goldPrices);
    return GoldPricesData.fromJson((res.data as Map).cast<String, dynamic>());
  }
}
