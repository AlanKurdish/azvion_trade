import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/positions_bloc.dart';
import '../widgets/open_orders.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/websocket_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/price_format.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';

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

/// "+$12.50", "-$3.10" or "$0.00"
String _signedMoney(double v) {
  final text = formatPrice(v);
  if (text.startsWith('-')) return '-\$${text.substring(1)}';
  return text == '0.00' ? '\$$text' : '+\$$text';
}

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
            BlocBuilder<PositionsBloc, PositionsState>(
              builder: (context, state) => PageHeader(
                title: t.tr('positions'),
                trailing: state is OpenPositionsLoaded && state.positions.isNotEmpty ? FloatingProfit(state: state) : null,
              ),
            ),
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
          return OpenOrders(state: state);
        }
        return const SizedBox();
      },
    );
  }
}

/// Small muted label over a value, one cell of the row of prices in a trade card.
class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value, required this.color, this.align = CrossAxisAlignment.start, this.note});

  final String label;
  final String value;
  final Color color;
  final CrossAxisAlignment align;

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
              fontSize: 14,
              fontWeight: FontWeight.w600,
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
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: state.trades.length + 1, // +1 for the total
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppCard(
                            key: const Key('historyPnl'),
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.tr('totalPnl'), style: TextStyle(color: c.muted, fontSize: 13)),
                                const SizedBox(height: 4),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _signedMoney(state.totalPnl),
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                      color: c.pnl(state.totalPnl),
                                      fontFeatures: _tabular,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text('${state.total} ${t.tr('closedTrades')}', style: TextStyle(color: c.muted, fontSize: 12.5)),
                              ],
                            ),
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

                    // Trade items (index - 1 because index 0 is the total)
                    final tradeIndex = index - 1;
                    final trade = state.trades[tradeIndex];
                    // Stored profitLoss is already net of the open commission
                    // (backend bakes the fee into P/L on close).
                    final pnl = double.tryParse(trade['profitLoss']?.toString() ?? '0') ?? 0;
                    final fee = feeOf(trade);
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
