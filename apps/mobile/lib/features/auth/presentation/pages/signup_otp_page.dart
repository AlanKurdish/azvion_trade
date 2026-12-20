import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/datasources/auth_remote_datasource.dart';
import '../signup_support.dart';
import 'signup_profile_page.dart';

/// Signup step 2: the SMS code. Verifies as soon as every box is filled.
class SignupOtpPage extends StatefulWidget {
  const SignupOtpPage({super.key, required this.phone, this.resendIn = 60, this.codeLength = 6, this.debugCode});

  /// E.164, +9647XXXXXXXXX.
  final String phone;
  final int resendIn;

  /// Digits in the code, from the server: 6, or 4 for the test code 0000.
  final int codeLength;

  /// Only on a local test server with no SMS gateway (debug builds).
  final String? debugCode;

  @override
  State<SignupOtpPage> createState() => _SignupOtpPageState();
}

class _SignupOtpPageState extends State<SignupOtpPage> {
  final _code = TextEditingController();
  Timer? _timer;
  late int _secondsLeft;
  bool _verifying = false;
  bool _resending = false;
  String? _error;
  String? _debugCode;
  late int _length;

  @override
  void initState() {
    super.initState();
    _length = widget.codeLength;
    _debugCode = widget.debugCode;
    _secondsLeft = widget.resendIn;
    _tick();
    // The red state goes away as soon as a new code is being typed.
    _code.addListener(() {
      if (_error != null && _code.text.isNotEmpty) setState(() => _error = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    setState(() => _secondsLeft = seconds);
    _tick();
  }

  void _tick() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _secondsLeft = _secondsLeft > 0 ? _secondsLeft - 1 : 0);
      if (_secondsLeft == 0) timer.cancel();
    });
  }

  Future<void> _verify() async {
    final t = AppLocalizations.of(context);
    final code = _code.text;
    if (code.length != _length || _verifying) return;

    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      await sl<AuthRemoteDatasource>().verifyOtp(widget.phone, code);
      if (!mounted) return;
      setState(() => _verifying = false);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SignupProfilePage(phone: widget.phone),
      ));
    } catch (e) {
      if (!mounted) return;
      _code.clear();
      setState(() {
        _verifying = false;
        _error = apiErrorText(t, e);
      });
    }
  }

  Future<void> _resend() async {
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final language = Localizations.localeOf(context).languageCode;
      final res = await sl<AuthRemoteDatasource>().requestOtp(widget.phone, language: language);
      if (!mounted) return;
      _code.clear();
      setState(() {
        _resending = false;
        _debugCode = kDebugMode ? res['debug_code']?.toString() : null;
        _length = (res['code_length'] as num?)?.toInt() ?? _length;
      });
      _startCountdown((res['resend_in'] as num?)?.toInt() ?? 60);
      messenger.showSnackBar(SnackBar(content: Text(t.tr('codeResent'))));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resending = false;
        _error = apiErrorText(t, e);
        _length = apiCodeLength(e) ?? _length;
      });
      final wait = apiRetryAfter(e);
      if (wait != null) _startCountdown(wait);
    }
  }

  String _clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final phoneText = formatIraqiPhone(widget.phone);

    return SignupScaffold(
      step: 2,
      title: t.tr('otpTitle'),
      subtitle: Text.rich(
        TextSpan(children: [
          ..._withPhone(t.tr('otpSentTo', args: {'phone': '\u0000'}), phoneText, c),
          const TextSpan(text: ' '),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Text(t.tr('changeNumber'),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.goldText)),
            ),
          ),
        ]),
      ),
      content: [
        OtpCodeField(
          key: ValueKey(_length),
          controller: _code,
          length: _length,
          // Stays enabled while verifying so it keeps focus and the keyboard.
          hasError: _error != null,
          onCompleted: (_) => _verify(),
        ),
        const SizedBox(height: 16),
        if (_error != null) ...[
          InlineNote(text: _error!, error: true),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(child: Text(t.tr('didntGetCode'), style: TextStyle(fontSize: 14, color: c.muted))),
            if (_secondsLeft > 0)
              Text(
                t.tr('resendIn', args: {'time': _clock(_secondsLeft)}),
                style: TextStyle(fontSize: 14, color: c.muted, fontFeatures: const [FontFeature.tabularFigures()]),
              )
            else
              TextButton(
                onPressed: _resending ? null : _resend,
                child: _resending
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.goldText))
                    : Text(t.tr('resendCode')),
              ),
          ],
        ),
        if (_debugCode != null) ...[
          const SizedBox(height: 16),
          InlineNote(text: 'Local test server, no SMS sent. Code: $_debugCode', icon: Icons.bug_report_outlined),
        ],
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder(
            valueListenable: _code,
            builder: (context, value, _) => PrimaryButton(
              label: t.tr('verify'),
              busy: _verifying,
              onPressed: value.text.length == _length ? _verify : null,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            t.tr('otpFootnote'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
          ),
        ],
      ),
    );
  }

  /// Splits the sentence around the phone so the number can be bold and LTR.
  List<InlineSpan> _withPhone(String sentence, String phone, AppColors c) {
    final parts = sentence.split('\u0000');
    return [
      TextSpan(text: parts.first),
      TextSpan(
        text: ltrIsolate(phone),
        style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
      ),
      if (parts.length > 1) TextSpan(text: parts[1]),
    ];
  }
}
