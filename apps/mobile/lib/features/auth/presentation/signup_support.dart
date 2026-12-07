import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/app_localizations.dart';

export '../../../core/network/api_errors.dart';

/// Iraqi mobile number in E.164 (+9647XXXXXXXXX), or null. Same rules as
/// the server: 0750..., 750..., 964750..., +964750... and Arabic digits.
String? normalizeIraqiPhone(String input) {
  var digits = input
      .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}')
      .replaceAllMapped(RegExp('[۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - 0x06F0}')
      .replaceAll(RegExp(r'[\s\-().]'), '');
  if (digits.startsWith('+')) {
    digits = digits.substring(1);
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  }
  if (digits.startsWith('964')) digits = digits.substring(3);
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (!RegExp(r'^7\d{9}$').hasMatch(digits)) return null;
  return '+964$digits';
}

/// +9647501234567 -> +964 750 123 4567
String formatIraqiPhone(String e164) {
  final local = e164.replaceFirst('+964', '');
  if (local.length != 10) return e164;
  return '+964 ${local.substring(0, 3)} ${local.substring(3, 6)} ${local.substring(6)}';
}

/// Route name of signup step 1, so later steps can return to it.
const signupPhoneRoute = '/signup/phone';

/// Opens signup at step 1.
Future<void> openSignup(BuildContext context, Widget phonePage) {
  return Navigator.of(context).push(MaterialPageRoute(
    settings: const RouteSettings(name: signupPhoneRoute),
    builder: (_) => phonePage,
  ));
}

/// Wraps [text] in LTR isolates so a phone number reads correctly inside
/// Arabic or Kurdish sentences.
String ltrIsolate(String text) => '${String.fromCharCode(0x2066)}$text${String.fromCharCode(0x2069)}';

/// Back button, "Step n of 3", progress bar, title and subtitle; the body
/// scrolls and [bottom] stays at the foot of the screen.
class SignupScaffold extends StatelessWidget {
  const SignupScaffold({
    super.key,
    required this.step,
    required this.title,
    required this.content,
    required this.bottom,
    this.subtitle,
  });

  final int step;
  final String title;
  final Widget? subtitle;
  final List<Widget> content;
  final Widget bottom;

  static const total = 3;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 24, 0),
              child: Row(
                children: [
                  const BackButton(),
                  const Spacer(),
                  Text(
                    t.tr('stepOf', args: {'step': '$step', 'total': '$total'}),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.muted),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: Row(
                children: [
                  for (var i = 1; i <= total; i++) ...[
                    if (i > 1) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 4,
                        decoration: BoxDecoration(
                          color: i <= step ? c.gold : c.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(height: 1.2, color: c.text),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    DefaultTextStyle.merge(
                      style: TextStyle(fontSize: 15, height: 1.5, color: c.muted),
                      child: subtitle!,
                    ),
                  ],
                  const SizedBox(height: 28),
                  ...content,
                ],
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), child: bottom),
          ],
        ),
      ),
    );
  }
}
