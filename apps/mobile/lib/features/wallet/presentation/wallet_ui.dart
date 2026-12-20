import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../data/wallet_models.dart';

/// "$1,250.00": the balance is kept in dollars.
String money(double v) {
  final fixed = v.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${v < 0 ? '-' : ''}\$$whole.${parts[1]}';
}

/// "2026-12-06 14:05", in the phone's time zone.
String shortDateTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// Parses what the user typed: "1,250.5", "1250,50" or Arabic-Indic digits.
/// Null when the commas fit neither reading ("1,250,50"): guessing could send
/// a far larger amount.
double? parseAmount(String raw) {
  var s = raw.trim();
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(eastern[i], '$i').replaceAll(persian[i], '$i');
  }
  s = s.replaceAll('٫', '.').replaceAll('٬', ',').replaceAll(' ', '');
  if (RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
    // A single comma with one or two digits after it is a decimal comma.
    s = s.replaceAll(',', '.');
  } else if (RegExp(r'^[1-9]\d{0,2}(,\d{3})+(\.\d{0,2})?$').hasMatch(s)) {
    // Commas between groups of three digits are thousands.
    s = s.replaceAll(',', '');
  }
  if (!RegExp(r'^\d+(\.\d{0,2})?$').hasMatch(s)) return null;
  return double.tryParse(s);
}

/// Keeps the amount field to digits and one decimal point (2 decimals).
final amountInputFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹.,٫]')),
  LengthLimitingTextInputFormatter(12),
];

Color statusColor(BuildContext context, WalletRequestStatus s) {
  final c = context.colors;
  return switch (s) {
    WalletRequestStatus.pending => c.warning,
    WalletRequestStatus.approved => c.buy,
    WalletRequestStatus.declined => c.sell,
    WalletRequestStatus.cancelled => c.muted,
  };
}

String statusLabel(AppLocalizations t, WalletRequestStatus s) => t.tr(switch (s) {
  WalletRequestStatus.pending => 'walletStatusPending',
  WalletRequestStatus.approved => 'walletStatusApproved',
  WalletRequestStatus.declined => 'walletStatusDeclined',
  WalletRequestStatus.cancelled => 'walletStatusCancelled',
});

/// What the status means for the user's money, in one line.
String statusExplain(AppLocalizations t, WalletRequest r) {
  final key = switch ((r.type, r.status)) {
    (WalletRequestType.deposit, WalletRequestStatus.pending) => 'walletExplainDepositPending',
    (WalletRequestType.deposit, WalletRequestStatus.approved) => 'walletExplainDepositApproved',
    (WalletRequestType.deposit, WalletRequestStatus.declined) => 'walletExplainDepositDeclined',
    (WalletRequestType.withdrawal, WalletRequestStatus.pending) => 'walletExplainWithdrawPending',
    (WalletRequestType.withdrawal, WalletRequestStatus.approved) => 'walletExplainWithdrawApproved',
    (WalletRequestType.withdrawal, WalletRequestStatus.declined) => 'walletExplainWithdrawDeclined',
    (_, WalletRequestStatus.cancelled) => 'walletExplainCancelled',
  };
  return t.tr(key, args: {'amount': money(r.amount)});
}

/// A label and a value on one line, used in the request sheet.
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.ltr = false,
    this.valueColor,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool ltr;
  final Color? valueColor;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13.5, color: c.muted)),
          ),
          const SizedBox(width: 12),
          // Align by the page direction, not the value's: an LTR amount still
          // sits at the far end of the row in Arabic and Kurdish.
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value,
                textAlign: ltr ? TextAlign.left : TextAlign.end,
                textDirection: ltr ? TextDirection.ltr : null,
                style: TextStyle(
                  fontSize: strong ? 15 : 13.5,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                  color: valueColor ?? c.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
