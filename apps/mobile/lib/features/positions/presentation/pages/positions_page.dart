import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/positions_bloc.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/websocket_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';

/// Smart decimal formatting based on price magnitude
String _formatPrice(double price) {
  if (price == 0) return '0';
  final abs = price.abs();
  if (abs >= 1000) return price.toStringAsFixed(2);
  if (abs >= 10) return price.toStringAsFixed(3);
  if (abs >= 1) return price.toStringAsFixed(4);
  return price.toStringAsFixed(5);
}

/// The fee for a trade (already resolved per-role on the backend and stored
/// on the trade record).
double _feeFor(dynamic trade) =>
    double.tryParse(trade['commission']?.toString() ?? '0') ?? 0;

/// Fee-adjusted live P/L for an open position: (real MT5 P/L − fee).
/// Before the first live tick arrives the position simply shows −fee, so the
/// trade visibly "starts in minus fee".
double _netPnlFor(dynamic trade, Map<String, dynamic>? pnl) {
  final fee = _feeFor(trade);
  // Backend already sends the net value; fall back to raw−fee, then to −fee.
  final net = (pnl?['netPnl'] as num?)?.toDouble();
  if (net != null) return net;
  final raw = (pnl?['mtProfit'] as num?)?.toDouble();
  if (raw != null) return raw - fee;
  return -fee;
}

/// A price the trade was bought or closed at, as it is stored: "$176.30". "—" when it is not known.
String _tradePrice(dynamic value) {
  final price = double.tryParse(value?.toString() ?? '') ?? 0;
  return price > 0 ? '\$${price.toStringAsFixed(2)}' : '—';
}

/// "2026-12-20 09:30" on this phone's clock, or null.
String? _tradeTime(dynamic value) {
  final time = DateTime.tryParse(value?.toString() ?? '');
  return time?.toLocal().toString().substring(0, 16);
}

/// "+$12.50" / "-$3.10"
String _signedMoney(double v) => '${v >= 0 ? '+' : ''}\$${v.toStringAsFixed(2)}';

const _tabular = [FontFeature.tabularFigures()];

class PositionsPage extends StatelessWidget {
  const PositionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => PositionsBloc(sl(), sl<WebSocketClient>())..add(LoadOpenPositions()),
      child: const _PositionsView(),
    );
  }
}

class _PositionsView extends StatefulWidget {
  const _PositionsView();

  @override
  State<_PositionsView> createState() => _PositionsViewState();
}

class _PositionsViewState extends State<_PositionsView> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    setState(() => _tabController.animateTo(index));
    final bloc = context.read<PositionsBloc>();
    if (index == 0) {
      bloc.add(LoadOpenPositions());
    } else {
      bloc.add(LoadHistory());
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: t.tr('positions')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: BlocBuilder<PositionsBloc, PositionsState>(
                buildWhen: (a, b) => b is OpenPositionsLoaded || a is OpenPositionsLoaded,
                builder: (context, state) {
                  final count = state is OpenPositionsLoaded ? state.positions.length : null;
                  return SegmentedToggle<int>(
                    options: {
                      0: count != null ? '${t.tr('openTrades')} · $count' : t.tr('openTrades'),
                      1: t.tr('history'),
                    },
                    value: _tabController.index,
                    onChanged: _selectTab,
                  );
                },
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                // The toggle above is the only way to switch, so each switch
                // also loads that tab's data.
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _OpenPositionsTab(),
                  _HistoryTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error message with a retry button.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return EmptyState(
      icon: Icons.error_outline,
      title: message,
      action: OutlinedButton(onPressed: onRetry, child: Text(t.tr('retry'))),
    );
  }
}

class _OpenPositionsTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return BlocBuilder<PositionsBloc, PositionsState>(
      builder: (context, state) {
        if (state is PositionsLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state is PositionsError) {
          return _ErrorView(
            message: state.message,
            onRetry: () => context.read<PositionsBloc>().add(LoadOpenPositions()),
          );
        }
        if (state is OpenPositionsLoaded) {
          if (state.positions.isEmpty) {
            return EmptyState(icon: Icons.inbox_outlined, title: t.tr('noOpenPositions'));
          }

          // Calculate total P&L — fee-adjusted (real P/L − fee). Each position
          // starts at −fee, so even before the first live tick the total reflects
          // the fees already "charged" inside the open positions.
          double totalPnl = 0;
          for (final trade in state.positions) {
            final tradeId = trade['id']?.toString() ?? '';
            totalPnl += _netPnlFor(trade, state.livePnl[tradeId]);
          }

          return RefreshIndicator(
            onRefresh: () async {
              context.read<PositionsBloc>().add(LoadOpenPositions());
            },
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              itemCount: state.positions.length + 1, // +1 for the total card
              itemBuilder: (context, index) {
                if (index == 0) {
                  // Total P/L summary
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.tr('totalPnl'), style: TextStyle(fontSize: 13, color: c.muted)),
                                const SizedBox(height: 4),
                                Text(
                                  _signedMoney(totalPnl),
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                    color: c.pnl(totalPnl),
                                    fontFeatures: _tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${state.positions.length} ${t.tr('positionsCount')}',
                            style: TextStyle(color: c.muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final trade = state.positions[index - 1];
                return _TradeCard(trade: trade, state: state);
              },
            ),
          );
        }
        return const SizedBox();
      },
    );
  }
}

/// Small muted label over a value, one cell of the row of prices in a trade card.
class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value, required this.color, this.align = CrossAxisAlignment.start, this.bold = false, this.note});

  final String label;
  final String value;
  final Color color;
  final CrossAxisAlignment align;
  final bool bold;

  /// Small text under the value, e.g. the time.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(label, style: TextStyle(color: c.muted, fontSize: 11.5)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: bold ? 15 : 14,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: color,
              fontFeatures: _tabular,
            ),
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 3),
          Text(note!, textDirection: TextDirection.ltr, style: TextStyle(color: c.muted, fontSize: 11.5)),
        ],
      ],
    );
  }
}

class _TradeCard extends StatelessWidget {
  final dynamic trade;
  final OpenPositionsLoaded state;

  const _TradeCard({required this.trade, required this.state});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final tradeId = trade['id']?.toString() ?? '';
    final symbolName = trade['symbol']?['displayName'] ?? 'Unknown';
    final mtSymbol = trade['symbol']?['mtSymbol']?.toString() ?? '';
    final symbolId = trade['symbolId']?.toString() ?? '';
    final type = trade['type']?.toString() ?? 'BUY';
    final isClosing = state.closingTradeId == tradeId;

    // Live P&L from WebSocket — fee-adjusted (real P/L − fee). Starts at −fee
    // before the first tick so the trade opens "in minus fee".
    final pnl = state.livePnl[tradeId];
    final unrealizedPnl = _netPnlFor(trade, pnl);

    // The pair's own live price; a symbol without a formula has only its MT5 name.
    final livePrice = state.livePrices[symbolId] ?? state.livePrices[mtSymbol];
    final liveFormulaPrice = (livePrice?['formulaPrice'] as num?)?.toDouble();
    final displayCurrentPrice = liveFormulaPrice;

    final isBuy = type == 'BUY';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Type + Symbol
            Row(
              children: [
                StatusPill(label: type, color: isBuy ? c.buy : c.sell),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    symbolName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: c.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Row 2: Bought at | Current | P&L. customerPrice is what the customer paid, on the
            // pair's own scale; openPrice is the MT5 one.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: BorderRadius.circular(AppRadius.tile),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _Cell(
                      label: t.tr('boughtAt'),
                      value: _tradePrice(trade['customerPrice']),
                      color: c.text,
                    ),
                  ),
                  Expanded(
                    child: _Cell(
                      label: t.tr('current'),
                      value: displayCurrentPrice != null ? '\$${_formatPrice(displayCurrentPrice)}' : '...',
                      color: c.goldText,
                      align: CrossAxisAlignment.center,
                    ),
                  ),
                  Expanded(
                    child: _Cell(
                      label: t.tr('pnl'),
                      value: _signedMoney(unrealizedPnl),
                      color: c.pnl(unrealizedPnl),
                      align: CrossAxisAlignment.end,
                      bold: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Row 3: Close button
            OutlinedButton(
              onPressed: isClosing
                  ? null
                  : () => _showCloseConfirmation(context, tradeId, symbolName),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.sell,
                side: BorderSide(color: c.sell.withValues(alpha: 0.5)),
                minimumSize: const Size.fromHeight(44),
              ),
              child: isClosing
                  ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.sell))
                  : Text(t.tr('closePosition'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  void _showCloseConfirmation(BuildContext context, String tradeId, String symbolName) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.tr('closePosition')),
        content: Text('${t.tr('close')} $symbolName?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t.tr('cancel')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<PositionsBloc>().add(ClosePositionRequested(tradeId));
            },
            style: TextButton.styleFrom(foregroundColor: c.sell),
            child: Text(t.tr('close'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _HistoryTab extends StatefulWidget {
  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  DateTime? _fromDate;
  DateTime? _toDate;

  void _loadWithFilters() {
    context.read<PositionsBloc>().add(LoadHistory(fromDate: _fromDate, toDate: _toDate));
  }

  Future<void> _pickDate(bool isFrom) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? (_fromDate ?? now) : (_toDate ?? now),
      firstDate: DateTime(2024),
      lastDate: now,
      builder: (context, child) {
        // Gold selection in the picker; the rest comes from the app theme.
        final c = context.colors;
        final scheme = Theme.of(context).colorScheme;
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: scheme.copyWith(
              primary: c.gold,
              onPrimary: c.onGold,
              surface: c.surface,
              onSurface: c.text,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromDate = picked;
        } else {
          _toDate = picked;
        }
      });
      _loadWithFilters();
    }
  }

  String _formatDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Widget _dateButton(AppColors c, {required DateTime? date, required String hint, required VoidCallback onTap}) {
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 16, color: c.goldText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date != null ? _formatDate(date) : hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: date != null ? c.text : c.muted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Column(
      children: [
        // Date filter bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(
            children: [
              Expanded(child: _dateButton(c, date: _fromDate, hint: t.tr('from'), onTap: () => _pickDate(true))),
              const SizedBox(width: 8),
              Expanded(child: _dateButton(c, date: _toDate, hint: t.tr('to'), onTap: () => _pickDate(false))),
              if (_fromDate != null || _toDate != null) ...[
                const SizedBox(width: 8),
                Material(
                  color: c.sellSoft,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      setState(() { _fromDate = null; _toDate = null; });
                      _loadWithFilters();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Icon(Icons.close, size: 18, color: c.sell),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Trade list
        Expanded(
          child: BlocBuilder<PositionsBloc, PositionsState>(
            builder: (context, state) {
              if (state is PositionsLoading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state is PositionsError) {
                return _ErrorView(message: state.message, onRetry: _loadWithFilters);
              }
              if (state is HistoryLoaded) {
                final stats = state.stats;
                final deposit = (stats['totalDeposit'] as num?)?.toDouble() ?? 0;
                final withdraw = (stats['totalWithdrawal'] as num?)?.toDouble() ?? 0;
                final totalPnl = (stats['totalPnl'] as num?)?.toDouble() ?? 0;
                final balance = (stats['balance'] as num?)?.toDouble() ?? 0;
                final closedCount = (stats['closedTradesCount'] as num?)?.toInt() ?? 0;

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: state.trades.length + 1, // +1 for stats header
                  itemBuilder: (context, index) {
                    // First item = stats card
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Balance card
                          AppCard(
                            borderColor: c.gold.withValues(alpha: 0.35),
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.tr('balance'), style: TextStyle(color: c.muted, fontSize: 13)),
                                const SizedBox(height: 4),
                                Text(
                                  '\$${balance.toStringAsFixed(2)}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: c.goldText, fontFeatures: _tabular),
                                ),
                                const SizedBox(height: 4),
                                Text('$closedCount ${t.tr('closedTrades')}', style: TextStyle(color: c.muted, fontSize: 12.5)),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Stats grid
                          Row(
                            children: [
                              _StatCard(
                                icon: Icons.arrow_downward,
                                iconColor: c.buy,
                                label: t.tr('deposit'),
                                value: '\$${deposit.toStringAsFixed(2)}',
                              ),
                              const SizedBox(width: 10),
                              _StatCard(
                                icon: Icons.arrow_upward,
                                iconColor: c.sell,
                                label: t.tr('withdraw'),
                                value: '\$${withdraw.toStringAsFixed(2)}',
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          // Full-width Total P/L card (commission hidden)
                          _StatCard(
                            icon: Icons.trending_up,
                            iconColor: c.pnl(totalPnl),
                            label: t.tr('totalPnl'),
                            value: _signedMoney(totalPnl),
                            valueColor: c.pnl(totalPnl),
                            fullWidth: true,
                          ),
                          const SizedBox(height: 12),
                          if (state.trades.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: EmptyState(icon: Icons.history, title: t.tr('noTradeHistory')),
                            ),
                        ],
                      );
                    }

                    // Trade items (index - 1 because index 0 is stats)
                    final tradeIndex = index - 1;
                    final trade = state.trades[tradeIndex];
                    // Stored profitLoss is already net of the open commission
                    // (backend bakes the fee into P/L on close).
                    final pnl = double.tryParse(trade['profitLoss']?.toString() ?? '0') ?? 0;
                    final fee = _feeFor(trade);
                    final symbolName = trade['symbol']?['displayName'] ?? 'Unknown';
                    final type = trade['type']?.toString() ?? 'BUY';
                    final isBuy = type == 'BUY';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                StatusPill(label: type, color: isBuy ? c.buy : c.sell),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    symbolName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: c.text),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      _signedMoney(pnl),
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.pnl(pnl), fontFeatures: _tabular),
                                    ),
                                    if (fee > 0)
                                      Text(
                                        '${t.tr('commission')}: -\$${fee.toStringAsFixed(2)}',
                                        style: TextStyle(color: c.muted, fontSize: 11),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            // Both on the pair's own scale. closePrice is the MT5 one, so it never
                            // stands in for a missing customerClosePrice.
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: c.raised,
                                borderRadius: BorderRadius.circular(AppRadius.tile),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _Cell(
                                      label: t.tr('boughtAt'),
                                      value: _tradePrice(trade['customerPrice']),
                                      color: c.text,
                                      note: _tradeTime(trade['openedAt']),
                                    ),
                                  ),
                                  Expanded(
                                    child: _Cell(
                                      label: t.tr('closedAt'),
                                      value: _tradePrice(trade['customerClosePrice']),
                                      color: c.text,
                                      align: CrossAxisAlignment.end,
                                      note: _tradeTime(trade['closedAt']),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              }
              return EmptyState(icon: Icons.history, title: t.tr('tapHistoryToLoad'));
            },
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color? valueColor;
  final bool fullWidth;

  const _StatCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.valueColor,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final card = AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          SymbolAvatar(icon: icon, color: iconColor, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: c.muted, fontSize: 12)),
                const SizedBox(height: 2),
                Text(
                  value,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: fullWidth ? 18 : 14,
                    color: valueColor ?? c.text,
                    fontFeatures: _tabular,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    // Inside a Row, _StatCard expects to be Expanded; standalone it fills the
    // parent Column's width.
    return fullWidth ? card : Expanded(child: card);
  }
}
