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

/// A text the admin may write under a product, in any of the three languages.
class ProductNote {
  const ProductNote({this.en, this.ar, this.ckb});
  final String? en;
  final String? ar;
  final String? ckb;

  /// In [languageCode], or in a language the admin did write it in; null when there is none.
  String? of(String languageCode) =>
      switch (languageCode) {
        'ar' => ar,
        'ckb' || 'ku' => ckb,
        _ => en,
      } ??
      en ??
      ckb ??
      ar;

  factory ProductNote.fromJson(Map<String, dynamic> j) =>
      ProductNote(en: _text(j['noteEn']), ar: _text(j['noteAr']), ckb: _text(j['noteCkb']));
}

class GoldPriceItem {
  GoldPriceItem({
    required this.id,
    required this.name,
    required this.price,
    required this.currency,
    this.priceUsd,
    this.priceIqd,
    this.note = const ProductNote(),
    this.isLive = false,
    this.imageUrl,
    this.updatedAt,
  });
  final String id;
  final LocalizedName name;
  final double price;

  /// What the price is in: the item's own currency (USD or IQD), or the page's when it has none.
  final String currency;

  /// The price in dollars and in dinars; null from an older server, or when [currency] is neither.
  final double? priceUsd;
  final double? priceIqd;

  /// Shown under the price, e.g. that it follows the gold price.
  final ProductNote note;

  /// The price follows the live gold or silver price right now; `gold:prices` brings the next ones.
  final bool isLive;

  /// The product picture the admin uploaded, as the server gives it (usually /uploads/gold/...).
  final String? imageUrl;
  final DateTime? updatedAt;

  factory GoldPriceItem.fromJson(Map<String, dynamic> j, {required String pageCurrency}) => GoldPriceItem(
        id: '${j['id']}',
        name: LocalizedName.fromJson(j),
        price: _num(j['price']),
        currency: _text(j['currency']) ?? pageCurrency,
        priceUsd: (j['priceUsd'] as num?)?.toDouble(),
        priceIqd: (j['priceIqd'] as num?)?.toDouble(),
        note: ProductNote.fromJson(j),
        isLive: j['isLive'] == true,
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

  factory GoldPriceGroup.fromJson(Map<String, dynamic> j, {required String pageCurrency}) => GoldPriceGroup(
        id: '${j['id']}',
        name: LocalizedName.fromJson(j),
        unit: '${j['unit'] ?? 'GRAM'}',
        items: ((j['items'] as List?) ?? const [])
            .map((e) => GoldPriceItem.fromJson((e as Map).cast<String, dynamic>(), pageCurrency: pageCurrency))
            .toList(),
      );
}

class GoldPricesData {
  GoldPricesData({required this.imageUrl, required this.updatedAt, required this.groups, this.usdToIqd});
  final String? imageUrl;
  final DateTime? updatedAt;
  final List<GoldPriceGroup> groups;

  /// The dinars for 1 dollar; null from an older server.
  final num? usdToIqd;

  factory GoldPricesData.fromJson(Map<String, dynamic> j) {
    final currency = _text(j['currency']) ?? 'IQD';
    return GoldPricesData(
      imageUrl: _text(j['imageUrl']),
      usdToIqd: j['usdToIqd'] as num?,
      updatedAt: j['updatedAt'] == null ? null : DateTime.tryParse('${j['updatedAt']}')?.toLocal(),
      groups: ((j['groups'] as List?) ?? const [])
          .map((e) => GoldPriceGroup.fromJson((e as Map).cast<String, dynamic>(), pageCurrency: currency))
          .toList(),
    );
  }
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
