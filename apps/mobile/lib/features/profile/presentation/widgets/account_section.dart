import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/websocket_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../dashboard/presentation/bloc/dashboard_bloc.dart';
import '../../../debit_cards/presentation/debit_cards_page.dart';
import '../../../gold_prices/data/gold_prices_datasource.dart' show LocalizedName;
import '../../../wallet/presentation/wallet_page.dart';
import '../../../wallet/presentation/wallet_ui.dart';

/// The money side of the profile: the balance with deposit and withdraw, the debit cards
/// that add a bonus to it, and this month's trading.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key, required this.balance});

  /// Without the bonus of the cards.
  final double balance;

  @override
  State<AccountSection> createState() => AccountSectionState();
}

class AccountSectionState extends State<AccountSection> {
  List<_ActiveCard> _loaded = const [];
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _clock;

  /// The ones that have not run out since they were loaded.
  Iterable<_ActiveCard> get _cards => _loaded.where((card) => !card.left.isNegative);

  @override
  void initState() {
    super.initState();
    loadCards();
    // Buying a card or opening a trade changes the balance, also from another phone.
    _subs.add(sl<WebSocketClient>().on('balance:updated').listen((_) => loadCards()));
    // Keeps the time left on the cards right.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  Future<void> loadCards() async {
    try {
      final res = await sl<ApiClient>().dio.get(ApiConstants.myDebitCards);
      final cards = [for (final e in res.data as List) _ActiveCard.fromJson((e as Map).cast<String, dynamic>())];
      if (mounted) setState(() => _loaded = cards);
    } catch (e) {
      debugPrint('The debit cards could not be loaded: $e'); // the ones already shown stay
    }
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards.toList();
    final bonus = cards.fold<double>(0, (sum, card) => sum + card.bonus);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BalanceCard(balance: widget.balance + bonus, bonus: bonus),
        const SizedBox(height: 12),
        _CardsCard(
          cards: cards,
          onBuy: () async {
            await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DebitCardsPage()));
            loadCards();
          },
        ),
        BlocBuilder<DashboardBloc, DashboardState>(
          builder: (context, state) => state is DashboardLoaded
              ? Padding(padding: const EdgeInsets.only(top: 12), child: _MonthCard(figures: state))
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// A debit card the user has bought and can still use.
class _ActiveCard {
  _ActiveCard.fromJson(Map<String, dynamic> j)
    : name = LocalizedName.fromJson(((j['debitCard'] ?? const {}) as Map).cast<String, dynamic>()),
      bonus = double.tryParse('${j['bonusAmount']}') ?? 0,
      percentage = double.tryParse('${j['percentage']}') ?? 0,
      expiresAt = DateTime.parse('${j['expiresAt']}');

  final LocalizedName name;
  final double bonus;
  final double percentage;
  final DateTime expiresAt;

  Duration get left => expiresAt.difference(DateTime.now());
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.balance, required this.bonus});

  /// With [bonus] in it.
  final double balance;
  final double bonus;

  void _openWallet(BuildContext context, [WalletAction? action]) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => WalletPage(startWith: action)));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.hero),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [c.gold, Color.lerp(c.gold, c.onGold, 0.14)!],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.tr('accountBalance'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.onGold.withValues(alpha: 0.72),
                  ),
                ),
              ),
              InkWell(
                onTap: () => _openWallet(context),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.tr('wallet'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.onGold),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: c.onGold),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              money(balance),
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: c.onGold,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (bonus > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.onGold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.credit_card, size: 14, color: c.onGold),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${t.tr('bonusBalance')}: +${money(bonus)}',
                      style: TextStyle(color: c.onGold, fontWeight: FontWeight.w600, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _HeroButton(
                  icon: Icons.south_west_rounded,
                  label: t.tr('deposit'),
                  filled: true,
                  onTap: () => _openWallet(context, WalletAction.deposit),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HeroButton(
                  icon: Icons.north_east_rounded,
                  label: t.tr('withdraw'),
                  onTap: () => _openWallet(context, WalletAction.withdraw),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Deposit / Withdraw on the gold card: graphite fill, or a graphite outline.
class _HeroButton extends StatelessWidget {
  const _HeroButton({required this.icon, required this.label, required this.onTap, this.filled = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = filled ? c.gold : c.onGold;
    return Material(
      color: filled ? c.onGold : c.onGold.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        side: filled ? BorderSide.none : BorderSide(color: c.onGold.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The active debit cards with the time they have left, and the way to buy one.
class _CardsCard extends StatelessWidget {
  const _CardsCard({required this.cards, required this.onBuy});

  final List<_ActiveCard> cards;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.credit_card, color: c.goldText, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.tr('debitCards'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: c.text),
                ),
              ),
              Flexible(child: TextButton(onPressed: onBuy, child: Text(t.tr('buyCard')))),
            ],
          ),
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4, end: 8),
              child: Text(t.tr('noActiveCards'), style: TextStyle(color: c.muted, fontSize: 13)),
            ),
          for (final card in cards)
            Container(
              margin: const EdgeInsetsDirectional.only(top: 8, end: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(AppRadius.tile)),
              child: Row(
                children: [
                  SymbolAvatar(icon: Icons.credit_card, color: c.goldText, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.name.of(lang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: c.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${card.percentage.toStringAsFixed(0)}%  •  +${money(card.bonus)}',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: c.goldText, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TimeLeft(card.left),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "5h 30m", in the warning colour during the last hour.
class _TimeLeft extends StatelessWidget {
  const _TimeLeft(this.left);

  final Duration left;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = left.inMinutes < 60 ? c.warning : c.buy;
    final minutes = '${left.inMinutes % 60}m';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.access_time, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          left.inHours > 0 ? '${left.inHours}h $minutes' : minutes,
          textDirection: TextDirection.ltr,
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// This month's profit or loss, the trades open now and the ones closed this month.
class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.figures});

  final DashboardLoaded figures;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final pnl = figures.monthlyPnl;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _figure(c, t.tr('monthlyPnl'), '${pnl > 0 ? '+' : ''}${money(pnl)}', c.pnl(pnl)),
          _figure(c, t.tr('openTrades'), '${figures.openTradesCount}', c.text),
          _figure(c, t.tr('closedThisMonth'), '${figures.closedTradesCount}', c.text),
        ],
      ),
    );
  }

  Widget _figure(AppColors c, String label, String value, Color color) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
        ],
      ),
    ),
  );
}
