import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_client.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';

class DebitCardsPage extends StatefulWidget {
  const DebitCardsPage({super.key});
  @override
  State<DebitCardsPage> createState() => _DebitCardsPageState();
}

class _DebitCardsPageState extends State<DebitCardsPage> {
  final ApiClient _api = sl<ApiClient>();
  List<dynamic> _cards = [];
  List<dynamic> _mine = [];
  double _balance = 0;
  bool _loading = true;
  String? _buyingId;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Future.wait([
        _api.dio.get(ApiConstants.debitCards),
        _api.dio.get(ApiConstants.myDebitCards),
        _api.dio.get(ApiConstants.balance),
      ]);
      _cards = res[0].data as List<dynamic>;
      _mine = res[1].data as List<dynamic>;
      _balance = double.tryParse((res[2].data['amount'] ?? 0).toString()) ?? 0;
    } catch (_) {
      _cards = [];
      _mine = [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Show a confirmation modal before purchasing the card. Returns true if
  /// the user confirmed, false otherwise.
  /// Show a confirmation modal before purchasing the card. Returns true if
  /// the user confirmed, false otherwise.
  Future<bool> _showConfirmModal(Map<String, dynamic> card) async {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final pct = double.tryParse(card['percentage'].toString()) ?? 0;
    final price = double.tryParse(card['price'].toString()) ?? 0;
    final hours = card['durationHours'] as int? ?? 0;
    final bonus = (_balance * pct) / 100;
    final newBalance = _balance - price + bonus;
    final notEnough = _balance < price;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      showDragHandle: false, // the sheet draws its own handle
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.hero)),
            border: Border(top: BorderSide(color: c.border)),
          ),
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.of(ctx).viewPadding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40, height: 4,
                decoration: BoxDecoration(color: c.border, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 18),

              // Card header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [c.gold, Color.lerp(c.gold, c.onGold, 0.14)!],
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Row(
                  children: [
                    Icon(Icons.credit_card, color: c.onGold, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _cardLabel(card, lang),
                            style: TextStyle(color: c.onGold, fontWeight: FontWeight.w700, fontSize: 16),
                          ),
                          Text(
                            '+${pct.toStringAsFixed(0)}%  •  ${hours}h',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: c.onGold.withValues(alpha: 0.8), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Detail rows
              _row(t.tr('balance'), '\$${_balance.toStringAsFixed(2)}'),
              _row(t.tr('cardPrice'), '-\$${price.toStringAsFixed(2)}', valueColor: c.sell),
              _row(t.tr('cardBonus'), '+\$${bonus.toStringAsFixed(2)}', valueColor: c.buy),
              Divider(height: 24, color: c.border),
              _row(
                t.tr('newBalance'),
                '${newBalance < 0 ? '-' : ''}\$${newBalance.abs().toStringAsFixed(2)}',
                valueColor: c.goldText,
                bold: true,
              ),
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  t.tr('cardActiveFor', args: {'hours': hours.toString()}),
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),

              if (notEnough) ...[
                const SizedBox(height: 12),
                InlineNote(text: t.tr('insufficientBalance'), error: true, icon: Icons.warning_amber),
              ],

              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(t.tr('cancel')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: notEnough ? null : () => Navigator.pop(ctx, true),
                      child: Text(
                        '${t.tr('confirm')} • \$${price.toStringAsFixed(2)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    return confirmed == true;
  }

  Widget _row(String label, String value, {Color? valueColor, bool bold = false}) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: c.muted, fontSize: 14)),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              fontSize: bold ? 17 : 14,
              color: valueColor ?? c.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onBuyTap(Map<String, dynamic> card) async {
    final confirmed = await _showConfirmModal(card);
    if (!confirmed) return;
    await _doBuy(card['id'].toString());
  }

  Future<void> _doBuy(String cardId) async {
    setState(() => _buyingId = cardId);
    try {
      await _api.dio.post(ApiConstants.buyDebitCard(cardId));
      if (!mounted) return;
      final t = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.tr('cardBoughtSuccess')), backgroundColor: context.colors.buy),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      String msg = 'Failed';
      try {
        msg = (e as dynamic).response?.data?['message']?.toString() ?? 'Failed';
      } catch (_) {}
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: context.colors.sell),
      );
    } finally {
      if (mounted) setState(() => _buyingId = null);
    }
  }

  String _cardLabel(Map<String, dynamic> c, String lang) {
    switch (lang) {
      case 'ar':
        return (c['nameAr'] ?? c['nameEn'] ?? '').toString();
      case 'ckb':
        return (c['nameCkb'] ?? c['nameEn'] ?? '').toString();
      default:
        return (c['nameEn'] ?? '').toString();
    }
  }

  String _remaining(String iso) {
    final end = DateTime.tryParse(iso);
    if (end == null) return '—';
    final ms = end.difference(DateTime.now()).inSeconds;
    if (ms <= 0) return 'expired';
    final h = ms ~/ 3600;
    final m = (ms % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }


  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(t.tr('debitCards'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  // Active cards
                  SectionLabel(t.tr('activeCards')),
                  if (_mine.isEmpty)
                    AppCard(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(t.tr('noActiveCards'), style: TextStyle(color: c.muted, fontSize: 14)),
                      ),
                    )
                  else
                    ..._mine.map((m) {
                      final card = m['debitCard'] as Map<String, dynamic>;
                      final bonus = double.tryParse(m['bonusAmount'].toString()) ?? 0;
                      final pct = double.tryParse(m['percentage'].toString()) ?? 0;
                      final remaining = _remaining(m['expiresAt'].toString());
                      final isLow = remaining != 'expired' &&
                          (DateTime.tryParse(m['expiresAt'].toString())?.difference(DateTime.now()).inMinutes ?? 99) < 60;
                      final timeColor = isLow ? c.warning : c.buy;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          color: Color.alphaBlend(c.goldSoft, c.surface),
                          borderColor: c.gold.withValues(alpha: 0.55),
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Container(
                                width: 46, height: 46,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: AlignmentDirectional.topStart,
                                    end: AlignmentDirectional.bottomEnd,
                                    colors: [c.gold, Color.lerp(c.gold, c.onGold, 0.14)!],
                                  ),
                                  borderRadius: BorderRadius.circular(AppRadius.tile),
                                ),
                                child: Icon(Icons.credit_card, color: c.onGold),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _cardLabel(card, lang),
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.text),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${pct.toStringAsFixed(0)}%  •  +\$${bonus.toStringAsFixed(2)}',
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(color: c.goldText, fontWeight: FontWeight.w600, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Icon(Icons.access_time, size: 14, color: timeColor),
                                  const SizedBox(height: 2),
                                  Text(
                                    remaining,
                                    style: TextStyle(fontSize: 12, color: timeColor, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),

                  const SizedBox(height: 16),
                  SectionLabel(t.tr('debitCards')),

                  // When the user already has an active card, show a banner
                  // and hide every "Buy" button — only one card at a time.
                  if (_mine.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: c.goldSoft,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: c.gold.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, color: c.goldText, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              t.tr('oneCardAtATime'),
                              style: TextStyle(color: c.goldText, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_cards.isEmpty)
                    AppCard(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(t.tr('noCardsAvailable'), style: TextStyle(color: c.muted, fontSize: 14)),
                      ),
                    )
                  else
                    ..._cards.map((card) {
                      final pct = double.tryParse(card['percentage'].toString()) ?? 0;
                      final price = double.tryParse(card['price'].toString()) ?? 0;
                      final hours = card['durationHours'] as int? ?? 0;
                      final isBuying = _buyingId == card['id'];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  SymbolAvatar(icon: Icons.credit_card, color: c.goldText, size: 44),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _cardLabel(card, lang),
                                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.text),
                                          maxLines: 1, overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '+${pct.toStringAsFixed(0)}%  •  ${hours}h',
                                          textDirection: TextDirection.ltr,
                                          style: TextStyle(color: c.goldText, fontWeight: FontWeight.w600, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '\$${price.toStringAsFixed(2)}',
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                      color: c.goldText,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  // Disable if a buy is already in flight, OR
                                  // if the user already owns an unexpired card.
                                  onPressed: (isBuying || _mine.isNotEmpty)
                                      ? null
                                      : () => _onBuyTap(card as Map<String, dynamic>),
                                  child: isBuying
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: c.onGold),
                                        )
                                      : Text(
                                          _mine.isNotEmpty ? t.tr('cardLocked') : t.tr('buyCard'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
