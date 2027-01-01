import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';

/// Whether a pair can be traded at this `price:update` now. While the market is closed, or
/// MetaTrader is away, the server sends the last price it has with `live: false`; an older server
/// does not say. The broker allows trading in MT5 trade mode 4.
bool isMarketOpen(Map<String, dynamic> price) =>
    price['live'] != false && ((price['tradeMode'] as num?)?.toInt() ?? 4) == 4;

/// Under a price that does not follow the market any more: "Last price 2026-12-30 20:41", on this
/// phone's clock. Without the time when the server does not know it.
class LastPriceNote extends StatelessWidget {
  const LastPriceNote({super.key, required this.price});

  final Map<String, dynamic> price;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12.5, color: context.colors.muted);
    final at = DateTime.tryParse('${price['at']}')?.toLocal().toString().substring(0, 16);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(Icons.schedule, size: 15, color: context.colors.muted),
          const SizedBox(width: 6),
          Flexible(child: Text(AppLocalizations.of(context).tr('lastPrice'), style: style)),
          if (at != null) ...[
            const SizedBox(width: 6),
            Text(
              at,
              key: const ValueKey('last_price_at'),
              textDirection: TextDirection.ltr,
              style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ],
      ),
    );
  }
}
