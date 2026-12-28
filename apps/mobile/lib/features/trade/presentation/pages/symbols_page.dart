import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../bloc/symbols_bloc.dart';
import '../widgets/comparison_line.dart';
import 'trade_detail_page.dart';
import '../../../../core/currency/currency_prefs.dart';
import '../../../../core/currency/currency_switch.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/websocket_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/price_format.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';

class SymbolsPage extends StatefulWidget {
  const SymbolsPage({super.key});

  @override
  State<SymbolsPage> createState() => _SymbolsPageState();
}

class _SymbolsPageState extends State<SymbolsPage> {
  final WebSocketClient _wsClient = sl<WebSocketClient>();
  final CurrencyPrefs _currency = sl<CurrencyPrefs>();
  final Map<String, Map<String, dynamic>> _livePrices = {};
  StreamSubscription? _priceSub;
  List<String> _subscribedSymbols = [];
  // Selected category id — empty string = All; 'uncat' = symbols with no category
  String _selectedCategoryId = '';
  // Cached user role so the buy/sell prices show the role-correct commission.
  // Defaults to USER for guests; loaded once from secure storage on init.
  String _userRole = 'USER';

  @override
  void initState() {
    super.initState();
    _loadUserRole();
    _currency.addListener(_currencyChanged);
    _priceSub = _wsClient.on('price:update').listen((data) {
      if (data is Map<String, dynamic> && data['symbol'] != null) {
        // Key by symbolId if available (formula prices), otherwise by mtSymbol
        final key = data['symbolId']?.toString() ?? data['symbol'].toString();
        setState(() {
          _livePrices[key] = data;
        });
      }
    });
  }

  void _currencyChanged() => setState(() {});

  Future<void> _loadUserRole() async {
    const storage = FlutterSecureStorage();
    final role = await storage.read(key: 'user_role');
    if (role != null && mounted) {
      setState(() => _userRole = role);
    }
  }

  void _subscribeToSymbols(List<dynamic> symbols) {
    final mtSymbols = symbols
        .map<String>((s) => s['mtSymbol']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();

    if (mtSymbols.isNotEmpty && mtSymbols.join(',') != _subscribedSymbols.join(',')) {
      if (_subscribedSymbols.isNotEmpty) {
        _wsClient.unsubscribePrices(_subscribedSymbols);
      }
      _wsClient.subscribePrices(mtSymbols);
      _subscribedSymbols = mtSymbols;
    }
  }

  @override
  void dispose() {
    _currency.removeListener(_currencyChanged);
    _priceSub?.cancel();
    if (_subscribedSymbols.isNotEmpty) {
      _wsClient.unsubscribePrices(_subscribedSymbols);
    }
    super.dispose();
  }

  /// Pick the right language field for the category name
  String _categoryLabel(Map<String, dynamic> cat, String langCode) {
    switch (langCode) {
      case 'ar':
        return cat['nameAr']?.toString() ?? cat['nameEn']?.toString() ?? '';
      case 'ckb':
        return cat['nameCkb']?.toString() ?? cat['nameEn']?.toString() ?? '';
      default:
        return cat['nameEn']?.toString() ?? '';
    }
  }

  /// The pairs under their categories, in the admin's order; those of no shown category come last,
  /// under null. Empty categories are left out.
  List<(Map<String, dynamic>?, List<dynamic>)> _sections(List<dynamic> symbols, List<dynamic> categories) {
    final ids = {for (final cat in categories) cat['id']};
    return [
      for (final cat in categories)
        (cat as Map<String, dynamic>, symbols.where((s) => s['categoryId'] == cat['id']).toList()),
      (null, symbols.where((s) => !ids.contains(s['categoryId'])).toList()),
    ].where((section) => section.$2.isNotEmpty).toList();
  }

  /// At least one pair can be traded now (MT5 trade mode 4).
  bool get _marketOpen => _livePrices.values.any((p) => ((p['tradeMode'] as num?)?.toInt() ?? 4) == 4);

  bool get _isLoggedIn {
    try {
      final authState = context.read<AuthBloc>().state;
      return authState is AuthAuthenticated;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final langCode = Localizations.localeOf(context).languageCode;

    return BlocProvider(
      create: (_) => sl<SymbolsBloc>()..add(LoadSymbols()),
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PageHeader(
                title: t.tr('markets'),
                // Known once the first price has arrived.
                trailing: _livePrices.isEmpty
                    ? null
                    : StatusPill(
                        label: t.tr(_marketOpen ? 'marketOpen' : 'marketClosed'),
                        color: _marketOpen ? c.buy : c.sell,
                        dot: true,
                      ),
              ),
              Expanded(child: _buildBody(t, langCode)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppLocalizations t, String langCode) {
    return BlocConsumer<SymbolsBloc, SymbolsState>(
          listener: (context, state) {
            if (state is SymbolsLoaded) {
              _subscribeToSymbols(state.symbols);
            }
          },
          builder: (context, state) {
            if (state is SymbolsLoading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state is SymbolsError) {
              return EmptyState(icon: Icons.cloud_off_outlined, title: state.message);
            }
            if (state is SymbolsLoaded) {
              if (state.symbols.isEmpty) {
                return EmptyState(icon: Icons.candlestick_chart_outlined, title: t.tr('noSymbols'));
              }

              final categories = state.categories;
              final sections = _sections(state.symbols, categories);
              final hasUncategorized = sections.any((s) => s.$1 == null);
              final chosen = sections.where((s) => (s.$1?['id'] ?? 'uncat') == _selectedCategoryId);

              // Only show symbols whose market is open (tradeMode == 4).
              // Symbols with no live price yet are kept visible while we wait
              // for the first WebSocket tick.
              bool isOpen(dynamic sym) {
                final lp = _livePrices[sym['id']?.toString() ?? '']
                    ?? _livePrices[sym['mtSymbol']?.toString() ?? ''];
                if (lp == null) return true; // waiting for first tick — keep visible
                final tm = (lp['tradeMode'] as num?)?.toInt() ?? 4;
                return tm == 4; // 4 = market open
              }

              // Each pair, with a heading before the first one of every category. A single
              // category, or a list without any, needs none.
              final headings = _selectedCategoryId.isEmpty && sections.any((s) => s.$1 != null);
              final rows = <Object>[
                for (final (category, symbols) in _selectedCategoryId.isEmpty ? sections : chosen)
                  if (symbols.where(isOpen).toList() case final open when open.isNotEmpty) ...[
                    if (headings)
                      _Heading(
                        key: ValueKey('heading_${category?['id'] ?? ''}'),
                        label: category == null ? t.tr('other') : _categoryLabel(category, langCode),
                      ),
                    ...open.cast<Object>(),
                  ],
              ];

              return Column(
                children: [
                  // Horizontal tab bar — from backend categories
                  if (categories.isNotEmpty || hasUncategorized)
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          Expanded(
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                              children: [
                                _TabChip(
                                  label: t.tr('all'),
                                  selected: _selectedCategoryId.isEmpty,
                                  onTap: () => setState(() => _selectedCategoryId = ''),
                                ),
                                ...categories.map((cat) => _TabChip(
                                      label: _categoryLabel(cat as Map<String, dynamic>, langCode),
                                      selected: _selectedCategoryId == cat['id'],
                                      onTap: () => setState(() => _selectedCategoryId = cat['id']?.toString() ?? ''),
                                    )),
                                if (hasUncategorized)
                                  _TabChip(
                                    label: t.tr('other'),
                                    selected: _selectedCategoryId == 'uncat',
                                    onTap: () => setState(() => _selectedCategoryId = 'uncat'),
                                  ),
                              ],
                            ),
                          ),
                          const CurrencySwitch(margin: EdgeInsetsDirectional.only(start: 8, end: 16)),
                        ],
                      ),
                    ),

                  // Symbol list — market-open only
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async {
                        context.read<SymbolsBloc>().add(LoadSymbols());
                      },
                      child: rows.isEmpty
                          ? EmptyState(icon: Icons.access_time, title: t.tr('marketClosed'))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              itemCount: rows.length,
                              itemBuilder: (context, index) {
                                final row = rows[index];
                                if (row is Widget) return row;
                                final sym = row as Map<String, dynamic>;
                                final livePrice = _livePrices[sym['id']?.toString() ?? '']
                                    ?? _livePrices[sym['mtSymbol']?.toString() ?? ''];
                                return _SymbolCard(
                                  key: ValueKey('pair_${sym['id']}'),
                                  symbol: sym,
                                  currency: _currency,
                                  livePrice: livePrice,
                                  isLoggedIn: _isLoggedIn,
                                  userRole: _userRole,
                                );
                              },
                            ),
                    ),
                  ),
                ],
              );
            }
            return const SizedBox();
          },
    );
  }
}

/// Category filter chip: gold fill when selected.
class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: selected ? c.gold : c.surface,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: selected ? c.gold : c.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? c.onGold : c.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a category above its pairs.
class _Heading extends StatelessWidget {
  const _Heading({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 10),
      child: Text(
        label,
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: context.colors.text),
      ),
    );
  }
}

class _SymbolCard extends StatelessWidget {
  final Map<String, dynamic> symbol;
  final CurrencyPrefs currency;
  final Map<String, dynamic>? livePrice;
  final bool isLoggedIn;
  final String userRole;

  const _SymbolCard({
    super.key,
    required this.symbol,
    required this.currency,
    this.livePrice,
    required this.isLoggedIn,
    this.userRole = 'USER',
  });

  /// Pick the role-correct commission, falling back to legacy `commission`.
  double get _commission {
    final fromRole = userRole == 'SHOP'
        ? double.tryParse((symbol['commissionShop'] ?? 0).toString()) ?? 0
        : double.tryParse((symbol['commissionUser'] ?? 0).toString()) ?? 0;
    if (fromRole > 0) return fromRole;
    return double.tryParse((symbol['commission'] ?? 0).toString()) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final formulaPrice = livePrice != null ? (livePrice!['formulaPrice'] as num?)?.toDouble() : null;
    final tradeMode = livePrice != null ? (livePrice!['tradeMode'] as num?)?.toInt() ?? 4 : null;
    final isSymbolOpen = tradeMode == null || tradeMode == 4;
    final isReadOnly = symbol['isReadOnly'] == true;
    final hasPrice = formulaPrice != null;
    final dinars = (livePrice?['formulaPriceIqd'] as num?)?.toDouble();

    final name = symbol['displayName']?.toString() ?? symbol['name']?.toString() ?? '';
    final amountLabel = symbol['amountLabel']?.toString() ?? '';
    final amount = symbol['amount']?.toString() ?? '';
    final subtitle = amountLabel.isNotEmpty ? '$amount ($amountLabel)' : amount;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        onTap: (isLoggedIn && !isReadOnly)
            ? () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => TradeDetailPage(symbol: symbol)),
                );
                if (result == true && context.mounted) {
                  context.read<SymbolsBloc>().add(LoadSymbols());
                }
              }
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Row 1: avatar + name/amount + status pill ─────
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SymbolAvatar(
                  icon: isReadOnly ? Icons.lock_outline : Icons.monetization_on_outlined,
                  color: isReadOnly ? c.warning : c.goldText,
                ),
                const SizedBox(width: 12),
                // Name — allowed to wrap to 2 lines so long Arabic/Kurdish
                // names stay fully readable.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, height: 1.25, color: c.text),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(color: c.muted, fontSize: 12.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isReadOnly)
                  StatusPill(label: t.tr('readOnly'), color: c.warning)
                else if (tradeMode != null)
                  StatusPill(
                    label: isSymbolOpen ? t.tr('open') : t.tr('closed'),
                    color: isSymbolOpen ? c.buy : c.sell,
                  ),
              ],
            ),

            const SizedBox(height: 12),

            // ── Row 2: SELL and BUY side by side, full card width ────
            if (hasPrice)
              Row(
                children: [
                  Expanded(
                    child: PriceTile(
                      label: t.tr('sell'),
                      value: formatPrice(currency.amount(formulaPrice, iqd: dinars)),
                      unit: currency.shown.code,
                      color: c.sell,
                      dimmed: isReadOnly,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PriceTile(
                      label: t.tr('buy'),
                      value: formatPrice(currency.amount(formulaPrice, iqd: dinars, fee: _commission)),
                      unit: currency.shown.code,
                      color: c.buy,
                      dimmed: isReadOnly,
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(color: c.warning, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      t.tr('waitingPrice'),
                      style: TextStyle(color: c.muted, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ComparisonLine(symbol: symbol, live: livePrice, currency: currency),
          ],
        ),
      ),
    );
  }
}
