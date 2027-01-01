import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../bloc/trade_bloc.dart';
import '../widgets/comparison_line.dart';
import '../widgets/last_price_note.dart';
import '../../../../core/currency/currency_prefs.dart';
import '../../../../core/currency/currency_switch.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/price_format.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../wallet/presentation/wallet_ui.dart';

class TradeDetailPage extends StatelessWidget {
  final Map<String, dynamic> symbol;
  const TradeDetailPage({super.key, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final symbolId = symbol['id']?.toString() ?? '';
    final mtSymbol = symbol['mtSymbol']?.toString() ?? '';

    return BlocProvider(
      create: (_) {
        final bloc = sl<TradeBloc>();
        bloc.subscribeToPriceStream(mtSymbol, symbolId: symbolId);
        return bloc;
      },
      child: _TradeDetailView(symbol: symbol),
    );
  }
}

class _TradeDetailView extends StatelessWidget {
  final Map<String, dynamic> symbol;
  const _TradeDetailView({required this.symbol});

  /// Pick the per-role commission, falling back to legacy `commission`.
  Future<double> _resolveCommission() async {
    const storage = FlutterSecureStorage();
    final role = (await storage.read(key: 'user_role')) ?? 'USER';
    final fromRole = role == 'SHOP'
        ? double.tryParse((symbol['commissionShop'] ?? 0).toString()) ?? 0
        : double.tryParse((symbol['commissionUser'] ?? 0).toString()) ?? 0;
    if (fromRole > 0) return fromRole;
    return double.tryParse((symbol['commission'] ?? 0).toString()) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final mtSymbol = symbol['mtSymbol']?.toString() ?? '';
    return FutureBuilder<double>(
      future: _resolveCommission(),
      builder: (context, snapshot) {
        final commission = snapshot.data ?? 0;
        return ListenableBuilder(
          listenable: sl<CurrencyPrefs>(),
          builder: (context, _) => _buildBody(context, mtSymbol, commission),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, String mtSymbol, double commission) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final currency = sl<CurrencyPrefs>();

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          context.read<TradeBloc>().unsubscribeFromPriceStream(mtSymbol);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(symbol['displayName'] ?? symbol['name'] ?? ''),
          actions: const [CurrencySwitch(margin: EdgeInsetsDirectional.only(end: 12))],
        ),
        body: BlocConsumer<TradeBloc, TradeState>(
          listener: (context, state) {
            if (state is TradeReady) {
              if (state.errorMessage != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.errorMessage!), backgroundColor: c.sell),
                );
              }
              if (state.successMessage != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.successMessage!), backgroundColor: c.buy),
                );
                // Navigate back and switch to Positions tab
                if (state.successMessage!.contains('opened') || state.successMessage!.contains('سەرکەوتوویی') || state.successMessage!.contains('بنجاح')) {
                  Navigator.pop(context, true);
                  mainShellKey.currentState?.switchToTab(2);
                }
              }
            }
          },
          builder: (context, state) {
            if (state is TradeLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            final tradeReady = state is TradeReady ? state : null;
            final liveBid = tradeReady?.liveBid;
            final liveAsk = tradeReady?.liveAsk;
            final liveFormulaPrice = tradeReady?.liveFormulaPrice;
            final isBuying = tradeReady?.isBuying ?? false;
            final hasFormula = liveFormulaPrice != null;
            final hasLive = hasFormula || liveBid != null || liveAsk != null;
            final livePrice = liveFormulaPrice ?? 0.0;
            final liveTotalCost = livePrice + commission;
            final dinars = (tradeReady?.live?['formulaPriceIqd'] as num?)?.toDouble();
            final isOpen = isMarketOpen(tradeReady?.live ?? const {});

            return Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Symbol info + live price card
                        AppCard(
                          radius: AppRadius.hero,
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  SymbolAvatar(icon: Icons.monetization_on_outlined, color: c.goldText, size: 48),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          symbol['displayName'] ?? '',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.text),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          mtSymbol,
                                          textDirection: TextDirection.ltr,
                                          style: TextStyle(color: c.muted, fontSize: 12.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (hasLive) ...[
                                    const SizedBox(width: 8),
                                    StatusPill(
                                      label: t.tr(isOpen ? 'live' : 'closed'),
                                      color: isOpen ? c.buy : c.sell,
                                      dot: true,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Live price display — SELL + BUY side by side
                              if (hasLive)
                                Builder(builder: (ctx) {
                                  final mid = liveFormulaPrice ?? liveAsk ?? liveBid ?? 0;
                                  // Spread = commission (matches what the user pays
                                  // vs. what they'd get back closing immediately).
                                  final sellPrice = currency.amount(mid, iqd: dinars);
                                  final buyPrice = currency.amount(mid, iqd: dinars, fee: commission);
                                  return Row(
                                    children: [
                                      Expanded(
                                        child: PriceTile(
                                          label: t.tr('sell'),
                                          value: formatPrice(sellPrice),
                                          unit: currency.shown.code,
                                          color: c.sell,
                                          large: true,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: PriceTile(
                                          label: t.tr('buy'),
                                          value: formatPrice(buyPrice),
                                          unit: currency.shown.code,
                                          color: c.buy,
                                          large: true,
                                        ),
                                      ),
                                    ],
                                  );
                                })
                              else
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: c.raised,
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 1.6, color: c.goldText),
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(t.tr('waitingPrice'), style: TextStyle(color: c.muted, fontSize: 13)),
                                      ),
                                    ],
                                  ),
                                ),
                              if (hasLive && !isOpen) LastPriceNote(price: tradeReady!.live!),
                              ComparisonLine(symbol: symbol, live: tradeReady?.live, currency: currency),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Trade info card — uses live formula price
                        AppCard(
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(t.tr('buyPrice'), style: TextStyle(fontSize: 14, color: c.muted)),
                              ),
                              Text(
                                liveFormulaPrice == null
                                    ? '...'
                                    : currency.shown == PriceCurrency.usd
                                    ? money(liveTotalCost)
                                    : '${formatPrice(currency.amount(livePrice, iqd: dinars, fee: commission))} ${currency.shown.code}',
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: c.goldText,
                                  fontSize: 20,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        InlineNote(text: t.tr('viewPositions')),
                      ],
                    ),
                  ),
                ),

                // Buy button, pinned to the foot of the screen
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                        onPressed: (isBuying || liveFormulaPrice == null || !isOpen)
                            ? null
                            : () {
                                context.read<TradeBloc>().add(OpenTradeRequested(symbol['id']));
                              },
                        icon: isBuying
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.muted))
                            : const Icon(Icons.shopping_cart_outlined, size: 20),
                        label: Text(
                          isBuying
                              ? t.tr('openingTrade')
                              : liveFormulaPrice != null && !isOpen
                              ? t.tr('marketClosed')
                              // What is taken from the balance, which is in dollars.
                              : liveFormulaPrice != null
                                  ? '${t.tr('buy')} · ${money(liveTotalCost)}'
                                  : t.tr('waitingPrice'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
