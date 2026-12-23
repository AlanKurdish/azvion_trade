import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/price_format.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../bloc/positions_bloc.dart';

const _tabular = [FontFeature.tabularFigures()];

double _number(dynamic value) => double.tryParse(value?.toString() ?? '') ?? 0;

/// The fee of a trade, worked out for the customer's role when it was opened.
double feeOf(dynamic trade) => _number(trade['commission']);

/// What closing a trade now would add to the account: its profit in MT5 less the fee. Until the
/// first live figure that is just the fee, so a trade starts in minus.
double netProfitOf(dynamic trade, Map<String, dynamic>? live) {
  final net = (live?['netPnl'] as num?)?.toDouble();
  if (net != null) return net;
  return ((live?['mtProfit'] as num?)?.toDouble() ?? 0) - feeOf(trade);
}

/// "0.07", and "0.005" where two decimals are not enough.
String _volume(dynamic lots) =>
    _number(lots).toStringAsFixed(4).replaceFirstMapped(RegExp(r'(\.\d\d)(\d*?)0*$'), (m) => '${m[1]}${m[2]}');

/// "2026.12.20 12:30:15" on this phone's clock.
String _time(dynamic value) {
  final time = DateTime.tryParse(value?.toString() ?? '');
  return time == null ? '—' : time.toLocal().toString().substring(0, 19).replaceAll('-', '.');
}

/// MetaTrader's own colours: blue for a purchase or a gain, red for a sale or a loss.
Color _blue(BuildContext context) => context.isDark ? const Color(0xFF5B9DFF) : const Color(0xFF1B62D1);
Color _profitColor(BuildContext context, double profit) => profit < 0 ? context.colors.sell : _blue(context);

/// An amount that takes at most this [share] of the screen's width; a longer one is drawn smaller.
class _Amount extends StatelessWidget {
  const _Amount(this.text, {required this.share, required this.style});

  final String text;
  final double share;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * share),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, textDirection: TextDirection.ltr, style: style.copyWith(fontFeatures: _tabular)),
      ),
    );
  }
}

/// The profit of all open trades together, for the top of the page: "-24.60 USD".
class FloatingProfit extends StatelessWidget {
  const FloatingProfit({super.key, required this.state});

  final OpenPositionsLoaded state;

  @override
  Widget build(BuildContext context) {
    final profit = state.positions.fold(
      0.0,
      (sum, trade) => sum + netProfitOf(trade, state.livePnl[trade['id']?.toString()]),
    );
    return _Amount(
      '${formatPrice(profit)} USD',
      share: 0.5,
      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: _profitColor(context, profit)),
    );
  }
}

/// The open trades the way MetaTrader lists them, a line for each. A tap shows a trade's fee and
/// the button that closes it; holding the line closes it too.
///
/// The app has no margin account, so none of MetaTrader's account figures belong here.
class OpenOrders extends StatefulWidget {
  const OpenOrders({super.key, required this.state});

  final OpenPositionsLoaded state;

  @override
  State<OpenOrders> createState() => _OpenOrdersState();
}

class _OpenOrdersState extends State<OpenOrders> {
  final _expanded = <String>{};

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final state = widget.state;
    final trades = state.positions;

    return RefreshIndicator(
      onRefresh: () async => context.read<PositionsBloc>().add(LoadOpenPositions()),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        children: [
          if (trades.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: EmptyState(icon: Icons.inbox_outlined, title: t.tr('noOpenPositions')),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(t.tr('tapOrderHint'), style: TextStyle(fontSize: 12, color: c.muted)),
            ),
          for (final trade in trades)
            _OrderRow(
              key: Key('order_${trade['id']}'),
              trade: trade,
              state: state,
              expanded: _expanded.contains(trade['id']?.toString()),
              onTap: () => setState(() {
                final id = trade['id']?.toString() ?? '';
                if (!_expanded.remove(id)) _expanded.add(id);
              }),
            ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({super.key, required this.trade, required this.state, required this.expanded, required this.onTap});

  final dynamic trade;
  final OpenPositionsLoaded state;
  final bool expanded;
  final VoidCallback onTap;

  String get _id => trade['id']?.toString() ?? '';
  String get _name => trade['symbol']?['displayName']?.toString() ?? '';

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final isBuy = trade['type']?.toString() != 'SELL';
    final live = state.livePnl[_id];
    final profit = netProfitOf(trade, live);
    // Many pairs follow one MT5 symbol, each with its own price. Only a pair without a formula is
    // known by its MT5 name.
    final price = state.livePrices[trade['symbolId']?.toString()] ?? state.livePrices[trade['symbol']?['mtSymbol']?.toString()];
    final now = (price?['formulaPrice'] as num?)?.toDouble();
    // customerPrice is what the customer paid, on the pair's own scale. openPrice is the MT5 one.
    final opened = _number(trade['customerPrice']);
    final isClosing = state.closingTradeId == _id;
    final small = TextStyle(fontSize: 14, height: 1.35, color: c.muted, fontFeatures: _tabular);

    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: isClosing ? null : () => _confirmClose(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              text: '$_name, ',
                              children: [
                                TextSpan(
                                  text: '${t.tr(isBuy ? 'buy' : 'sell').toLowerCase()} ${_volume(trade['lotSize'])}',
                                  style: TextStyle(color: isBuy ? _blue(context) : c.sell),
                                ),
                              ],
                            ),
                            style: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w700, color: c.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${opened > 0 ? formatPrice(opened) : '—'} → ${now == null ? '—' : formatPrice(now)}',
                            textDirection: TextDirection.ltr,
                            style: small,
                          ),
                          Text(_time(trade['openedAt']), textDirection: TextDirection.ltr, style: small.copyWith(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (isClosing)
                      SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: c.muted))
                    else
                      _Amount(
                        formatPrice(profit),
                        share: 0.36,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _profitColor(context, profit)),
                      ),
                  ],
                ),
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
                  alignment: Alignment.topCenter,
                  child: expanded ? _details(context, isClosing) : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _details(BuildContext context, bool isClosing) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final style = TextStyle(fontSize: 13, color: c.muted, fontFeatures: _tabular);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(child: Text(t.tr('commission'), style: style)),
              const SizedBox(width: 12),
              Text(formatPrice(feeOf(trade)), textDirection: TextDirection.ltr, style: style.copyWith(color: c.text)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: isClosing ? null : () => _confirmClose(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.sell,
            side: BorderSide(color: c.sell.withValues(alpha: 0.5)),
            minimumSize: const Size.fromHeight(44),
          ),
          child: Text(t.tr('closePosition'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  void _confirmClose(BuildContext context) {
    final t = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.tr('closePosition')),
        content: Text('${t.tr('close')} $_name?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.tr('cancel'))),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<PositionsBloc>().add(ClosePositionRequested(_id));
            },
            style: TextButton.styleFrom(foregroundColor: context.colors.sell),
            child: Text(t.tr('close'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
