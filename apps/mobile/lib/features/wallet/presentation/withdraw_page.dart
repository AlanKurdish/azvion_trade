import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../data/wallet_datasource.dart';
import 'wallet_ui.dart';

const _minAmount = 1.0;

/// Ask for money to be paid out to the user's own FIB account.
class WithdrawPage extends StatefulWidget {
  const WithdrawPage({super.key, required this.withdrawable, required this.open, this.datasource});

  final double withdrawable;
  final bool open;
  final WalletDatasource? datasource;

  @override
  State<WithdrawPage> createState() => _WithdrawPageState();
}

class _WithdrawPageState extends State<WithdrawPage> {
  final _amount = TextEditingController();
  final _account = TextEditingController();
  final _name = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  String? _amountError;
  String? _accountError;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _account.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final t = AppLocalizations.of(context);
    final amount = parseAmount(_amount.text);
    final account = _account.text.trim();
    setState(() {
      _error = null;
      _amountError = amount == null
          ? t.tr('walletAmountRequired')
          : amount < _minAmount
          ? t.tr('walletAmountMin', args: {'min': money(_minAmount)})
          : amount > widget.withdrawable + 0.001
          ? t.tr('walletAmountOverBalance', args: {'balance': money(widget.withdrawable)})
          : null;
      _accountError = account.length < 4 ? t.tr('walletAccountRequired') : null;
    });
    if (_amountError != null || _accountError != null) return;
    setState(() => _busy = true);
    try {
      await (widget.datasource ?? sl<WalletDatasource>()).withdraw(
        amount: amount!,
        payoutAccount: account,
        payoutName: _name.text,
        note: _note.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(t, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    if (!widget.open || widget.withdrawable < _minAmount) {
      return Scaffold(
        appBar: AppBar(title: Text(t.tr('withdraw'))),
        body: EmptyState(
          icon: widget.open ? Icons.account_balance_wallet_outlined : Icons.lock_clock_outlined,
          title: t.tr(widget.open ? 'walletNothingToWithdraw' : 'walletWithdrawalsClosed'),
          message: t.tr(widget.open ? 'walletNothingToWithdrawHint' : 'walletWithdrawalsClosedHint'),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(t.tr('withdraw'))),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            AppCard(
              child: Row(
                children: [
                  SymbolAvatar(icon: Icons.account_balance_wallet_outlined, color: c.goldText, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.tr('walletWithdrawable'), style: TextStyle(fontSize: 13, color: c.muted)),
                        const SizedBox(height: 2),
                        Text(
                          money(widget.withdrawable),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FieldLabel(
              label: t.tr('walletAmount'),
              child: Directionality(
                // Amounts read left to right in every language: "$ 250.00".
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: const Key('withdrawAmount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: amountInputFormatters,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    prefixText: '\$ ',
                    hintText: '0.00',
                    errorText: _amountError,
                    suffixIcon: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: TextButton(
                        key: const Key('withdrawMax'),
                        onPressed: () => setState(() {
                          // Round down so the amount never goes over the balance.
                          final max = (widget.withdrawable * 100).floor() / 100;
                          _amount.text = max.toStringAsFixed(2);
                          _amountError = null;
                        }),
                        child: Text(t.tr('walletMax')),
                      ),
                    ),
                  ),
                  onChanged: (_) {
                    if (_amountError != null) setState(() => _amountError = null);
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            FieldLabel(
              label: t.tr('walletYourFibAccount'),
              helper: t.tr('walletYourFibAccountHint'),
              child: TextField(
                key: const Key('withdrawAccount'),
                controller: _account,
                maxLength: 50,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\n\r]'))],
                decoration: InputDecoration(hintText: '07XX XXX XXXX', errorText: _accountError, counterText: ''),
                onChanged: (_) {
                  if (_accountError != null) setState(() => _accountError = null);
                },
              ),
            ),
            const SizedBox(height: 16),
            FieldLabel(
              label: t.tr('walletAccountHolderOptional'),
              child: TextField(
                controller: _name,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(hintText: t.tr('walletAccountHolderHint'), counterText: ''),
              ),
            ),
            const SizedBox(height: 16),
            FieldLabel(
              label: t.tr('walletNoteOptional'),
              child: TextField(
                controller: _note,
                maxLength: 500,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(hintText: t.tr('walletNoteHint'), counterText: ''),
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 16), InlineNote(text: _error!, error: true)],
            const SizedBox(height: 20),
            PrimaryButton(
              key: const Key('withdrawSubmit'),
              label: t.tr('walletSubmitWithdraw'),
              icon: Icons.send_rounded,
              busy: _busy,
              onPressed: _submit,
            ),
            const SizedBox(height: 12),
            InlineNote(text: t.tr('walletWithdrawHoldNote')),
          ],
        ),
      ),
    );
  }
}
