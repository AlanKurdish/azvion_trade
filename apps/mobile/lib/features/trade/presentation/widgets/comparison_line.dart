import 'package:flutter/material.dart';
import '../../../../core/currency/currency_prefs.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/price_format.dart';
import '../../../../l10n/app_localizations.dart';

/// Under the price of a pair: the price of the one the admin chose to compare it with, such as
/// 1 kilo of silver under a bar of 1.5. Nothing without one, or before its first price.
class ComparisonLine extends StatelessWidget {
  const ComparisonLine({super.key, required this.symbol, required this.live, this.currency});

  final Map<String, dynamic> symbol;

  /// The newest `price:update` of the pair, which brings this price with it.
  final Map<String, dynamic>? live;

  /// Left out where prices are always in dollars, as those of a trade are.
  final CurrencyPrefs? currency;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final other = symbol['compare'];
    final now = live?['compare'];
    final usd = now is Map ? now['price'] : null;
    if (other is! Map || now is! Map || usd is! num) return const SizedBox.shrink();
    final metal = other['metal'];
    final name = metal is String
        ? AppLocalizations.of(context).tr(metal == 'XAGUSD' ? 'silverOunce' : 'goldOunce')
        : '${other['displayName'] ?? ''}';
    final dollars = usd.toDouble();
    final price = currency?.amount(dollars, iqd: (now['priceIqd'] as num?)?.toDouble()) ?? dollars;
    return Container(
      key: const ValueKey('comparison'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(AppRadius.tile)),
      child: Row(
        children: [
          Icon(Icons.compare_arrows_rounded, size: 17, color: c.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.25, color: c.muted),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${formatPrice(price)} ${(currency?.shown ?? PriceCurrency.usd).code}',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
