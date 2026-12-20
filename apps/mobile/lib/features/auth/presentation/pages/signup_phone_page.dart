import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/datasources/auth_remote_datasource.dart';
import '../signup_support.dart';
import 'signup_otp_page.dart';

/// Signup step 1: the phone number. Sends the SMS code.
class SignupPhonePage extends StatefulWidget {
  const SignupPhonePage({super.key});

  @override
  State<SignupPhonePage> createState() => _SignupPhonePageState();
}

class _SignupPhonePageState extends State<SignupPhonePage> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _taken = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = AppLocalizations.of(context);
    final phone = normalizeIraqiPhone(_controller.text);
    if (phone == null) {
      setState(() {
        _error = t.tr('err_invalid_phone');
        _taken = false;
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _taken = false;
    });
    try {
      final language = Localizations.localeOf(context).languageCode;
      final res = await sl<AuthRemoteDatasource>().requestOtp(phone, language: language);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SignupOtpPage(
          phone: phone,
          resendIn: (res['resend_in'] as num?)?.toInt() ?? 60,
          codeLength: (res['code_length'] as num?)?.toInt() ?? 6,
          debugCode: kDebugMode ? res['debug_code']?.toString() : null,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      final code = apiErrorCode(e);
      // A code was sent a moment ago: carry on to the code screen.
      if (code == 'resend_too_soon') {
        setState(() => _busy = false);
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SignupOtpPage(
            phone: phone,
            resendIn: apiRetryAfter(e) ?? 60,
            codeLength: apiCodeLength(e) ?? 6,
          ),
        ));
        return;
      }
      setState(() {
        _busy = false;
        _error = apiErrorText(t, e);
        _taken = code == 'phone_taken';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;

    return SignupScaffold(
      step: 1,
      title: t.tr('signupPhoneTitle'),
      subtitle: Text(t.tr('signupPhoneSubtitle')),
      content: [
        FieldLabel(
          label: t.tr('phoneNumber'),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.telephoneNumberNational],
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹ +]')),
                LengthLimitingTextInputFormatter(20),
              ],
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, letterSpacing: 0.5, color: c.text),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: '750 123 4567',
                prefixIcon: Container(
                  margin: const EdgeInsetsDirectional.only(end: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(border: BorderDirectional(end: BorderSide(color: c.border))),
                  child: Center(
                    widthFactor: 1,
                    child: Text('IQ +964', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: c.text)),
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(minHeight: 56),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                errorText: _error == null ? null : '',
                errorStyle: const TextStyle(height: 0, fontSize: 0),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          InlineNote(text: _error!, error: true)
        else
          InlineNote(text: t.tr('iraqiOnlyHint')),
        if (_taken) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t.tr('signIn')),
            ),
          ),
        ],
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryButton(label: t.tr('sendCode'), busy: _busy, onPressed: _send),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(t.tr('haveAccount'), style: TextStyle(fontSize: 14, color: c.muted)),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(t.tr('signIn')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
