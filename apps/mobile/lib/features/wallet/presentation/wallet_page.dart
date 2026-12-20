import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_errors.dart';
import '../../../core/network/websocket_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../data/wallet_datasource.dart';
import '../data/wallet_models.dart';
import 'deposit_page.dart';
import 'withdraw_page.dart';
import 'wallet_ui.dart';

enum WalletAction { deposit, withdraw }

/// Balance, deposit and withdraw, and the user's requests.
///
/// [startWith] opens the deposit or withdraw form once the wallet has loaded,
/// so going back from the form shows the new request in the history.
class WalletPage extends StatefulWidget {
  const WalletPage({super.key, this.startWith});

  final WalletAction? startWith;

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  final _data = sl<WalletDatasource>();
  final List<StreamSubscription<dynamic>> _subs = [];
  WalletOverview? _overview;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    final ws = sl<WebSocketClient>();
    // The admin decided, or the balance moved elsewhere: show it at once.
    for (final event in const ['wallet:updated', 'balance:updated']) {
      _subs.add(ws.on(event).listen((_) => _load(quiet: true)));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _loading = _overview == null);
    try {
      final o = await _data.overview();
      if (!mounted) return;
      final first = _overview == null;
      setState(() {
        _overview = o;
        _error = null;
        _loading = false;
      });
      if (first && widget.startWith != null) {
        _open(widget.startWith == WalletAction.deposit
            ? DepositPage(fib: o.fib)
            : WithdrawPage(withdrawable: o.withdrawable, open: o.fib.withdrawalsOpen));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_overview == null) _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _open(Widget page) async {
    final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => page));
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).tr('walletRequestSent'))),
      );
    }
    _load(quiet: true);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final o = _overview;
    return Scaffold(
      appBar: AppBar(title: Text(t.tr('wallet'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : o == null
              ? EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: t.tr('walletLoadFailed'),
                  message: _error == null ? null : apiErrorText(t, _error!),
                  action: OutlinedButton(onPressed: _load, child: Text(t.tr('retry'))),
                )
              : RefreshIndicator(
                  color: c.gold,
                  onRefresh: () => _load(quiet: true),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      _hero(context, o),
                      const SizedBox(height: 20),
                      SectionLabel(t.tr('walletHistory')),
                      if (o.requests.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: t.tr('walletNoRequests'),
                            message: t.tr('walletNoRequestsHint'),
                          ),
                        )
                      else
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < o.requests.length; i++) ...[
                                if (i > 0) Divider(height: 1, indent: 68, color: c.border),
                                _RequestRow(request: o.requests[i], onTap: () => _details(o.requests[i])),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _hero(BuildContext context, WalletOverview o) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final bonus = o.effectiveBalance - o.balance;
    Widget stat(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.onGold.withValues(alpha: 0.7))),
              const SizedBox(height: 3),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: c.onGold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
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
          Text(
            t.tr('accountBalance'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.onGold.withValues(alpha: 0.72)),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              money(o.balance),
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
          const SizedBox(height: 16),
          Row(
            children: [
              stat(t.tr('walletWithdrawable'), money(o.withdrawable)),
              if (o.onHold > 0) stat(t.tr('walletOnHold'), money(o.onHold)),
              if (bonus >= 0.01) stat(t.tr('bonusBalance'), '+${money(bonus)}'),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _HeroButton(
                  icon: Icons.south_west_rounded,
                  label: t.tr('deposit'),
                  filled: true,
                  onTap: () => _open(DepositPage(fib: o.fib)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HeroButton(
                  icon: Icons.north_east_rounded,
                  label: t.tr('withdraw'),
                  onTap: () => _open(WithdrawPage(withdrawable: o.withdrawable, open: o.fib.withdrawalsOpen)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _details(WalletRequest r) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      builder: (_) => _RequestSheet(request: r, data: _data),
    );
    if (changed == true) _load(quiet: true);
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
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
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

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.request, required this.onTap});

  final WalletRequest request;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final r = request;
    final color = statusColor(context, r.status);
    final sign = r.isDeposit ? '+' : '−';
    final amountColor = switch (r.status) {
      WalletRequestStatus.approved => r.isDeposit ? c.buy : c.text,
      WalletRequestStatus.pending => c.text,
      _ => c.muted,
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SymbolAvatar(
              icon: r.isDeposit ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: r.isDeposit ? c.buy : c.goldText,
              size: 40,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.tr(r.isDeposit ? 'deposit' : 'withdraw'),
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: c.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    shortDateTime(r.createdAt),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$sign${money(r.amount)}',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: amountColor,
                    decoration: r.status == WalletRequestStatus.declined || r.status == WalletRequestStatus.cancelled
                        ? TextDecoration.lineThrough
                        : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                StatusPill(label: statusLabel(t, r.status), color: color),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything about one request: amounts, notes, the receipt, and cancel.
class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.request, required this.data});

  final WalletRequest request;
  final WalletDatasource data;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  Future<Uint8List>? _receipt;
  bool _cancelling = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.request.hasReceipt) _receipt = widget.data.receipt(widget.request.id);
  }

  Future<void> _cancel() async {
    final t = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.tr('walletCancelTitle')),
        content: Text(t.tr(widget.request.isDeposit ? 'walletCancelDepositBody' : 'walletCancelWithdrawBody')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.tr('walletKeep'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.sell),
            child: Text(t.tr('walletCancelRequest')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _cancelling = true;
      _error = null;
    });
    try {
      await widget.data.cancel(widget.request.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _cancelling = false;
          _error = apiErrorText(t, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final r = widget.request;
    final color = statusColor(context, r.status);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.tr(r.isDeposit ? 'walletDepositRequest' : 'walletWithdrawRequest'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.text),
                    ),
                  ),
                  StatusPill(label: statusLabel(t, r.status), color: color, dot: true),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                child: Text(statusExplain(t, r), style: TextStyle(fontSize: 13.5, height: 1.45, color: c.text)),
              ),
              const SizedBox(height: 8),
              DetailRow(
                label: t.tr(r.isDeposit ? 'walletAmountYouSent' : 'walletAmountRequested'),
                value: money(r.requestedAmount),
                ltr: true,
              ),
              if (r.amountChanged)
                DetailRow(
                  label: t.tr('walletAmountSettled'),
                  value: money(r.amount),
                  ltr: true,
                  strong: true,
                  valueColor: c.goldText,
                ),
              if (r.paymentNumber != null)
                DetailRow(label: t.tr('walletPaymentNumber'), value: r.paymentNumber!, ltr: true),
              DetailRow(label: t.tr('walletRequestedAt'), value: shortDateTime(r.createdAt), ltr: true),
              if (r.reviewedAt != null)
                DetailRow(label: t.tr('walletReviewedAt'), value: shortDateTime(r.reviewedAt!), ltr: true),
              if (r.payoutAccount != null) DetailRow(label: t.tr('walletFibAccount'), value: r.payoutAccount!, ltr: true),
              if (r.payoutName != null) DetailRow(label: t.tr('walletAccountHolder'), value: r.payoutName!),
              if (r.userNote != null) ...[
                const SizedBox(height: 8),
                _NoteBox(label: t.tr('walletYourNote'), text: r.userNote!),
              ],
              if (r.adminNote != null) ...[
                const SizedBox(height: 8),
                _NoteBox(label: t.tr('walletAdminNote'), text: r.adminNote!, highlight: true),
              ],
              if (_receipt != null) ...[
                const SizedBox(height: 16),
                SectionLabel(t.tr('walletReceipt'), padding: const EdgeInsetsDirectional.only(start: 2, bottom: 8)),
                FutureBuilder<Uint8List>(
                  future: _receipt,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return InlineNote(text: t.tr('walletReceiptFailed'), error: true);
                    }
                    if (!snap.hasData) {
                      return Container(
                        height: 180,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(AppRadius.control)),
                        child: const CircularProgressIndicator(),
                      );
                    }
                    return GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ReceiptViewer(bytes: snap.data!)),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        child: Image.memory(
                          snap.data!,
                          height: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => InlineNote(text: t.tr('walletReceiptFailed'), error: true),
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                InlineNote(text: _error!, error: true),
              ],
              if (r.isPending) ...[
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _cancelling ? null : _cancel,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.sell,
                    side: BorderSide(color: c.sell.withValues(alpha: 0.5)),
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: _cancelling
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.sell))
                      : const Icon(Icons.close_rounded, size: 18),
                  label: Text(t.tr('walletCancelRequest')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.label, required this.text, this.highlight = false});

  final String label;
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? c.goldSoft : c.raised,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: highlight ? c.goldText : c.muted)),
          const SizedBox(height: 4),
          Text(text, style: TextStyle(fontSize: 14, height: 1.45, color: c.text)),
        ],
      ),
    );
  }
}

/// The receipt full screen, with pinch to zoom.
class ReceiptViewer extends StatelessWidget {
  const ReceiptViewer({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(AppLocalizations.of(context).tr('walletReceipt')),
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
      ),
    );
  }
}
