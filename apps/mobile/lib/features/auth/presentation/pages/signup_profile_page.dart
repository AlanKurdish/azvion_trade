import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../profile/presentation/pages/privacy_policy_page.dart';
import '../../data/datasources/auth_remote_datasource.dart';
import '../bloc/auth_bloc.dart';
import '../signup_support.dart';

/// Signup step 3: first and last name, gender, age and password. Creates the account and
/// signs the user in.
class SignupProfilePage extends StatefulWidget {
  const SignupProfilePage({super.key, required this.phone});

  /// Verified number, E.164.
  final String phone;

  @override
  State<SignupProfilePage> createState() => _SignupProfilePageState();
}

class _SignupProfilePageState extends State<SignupProfilePage> {
  static const minAge = 18;

  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _age = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final TapGestureRecognizer _privacyTap;

  String? _gender;
  bool _genderMissing = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _privacyTap = TapGestureRecognizer()
      ..onTap = () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()));
  }

  @override
  void dispose() {
    _privacyTap.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _age.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final t = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    final formOk = _formKey.currentState!.validate();
    setState(() => _genderMissing = _gender == null);
    if (!formOk || _gender == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await sl<AuthRemoteDatasource>().register(
        phone: widget.phone,
        firstName: _clean(_firstName.text),
        lastName: _clean(_lastName.text),
        gender: _gender!,
        age: int.parse(_digits(_age.text)),
        password: _password.text,
        passwordConfirmation: _confirm.text,
        language: Localizations.localeOf(context).languageCode,
      );
      if (!mounted) return;
      final user = data['user'];
      context.read<AuthBloc>().add(AuthSessionStarted(user: user is Map ? Map<String, dynamic>.from(user) : null));
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      final code = apiErrorCode(e);
      setState(() {
        _busy = false;
        _error = apiErrorText(t, e);
      });
      // The verification ran out or was used: back to the phone step.
      if (code == 'phone_not_verified' || code == 'otp_expired') {
        final messenger = ScaffoldMessenger.of(context);
        final text = _error!;
        Navigator.of(context).popUntil((route) => route.isFirst || route.settings.name == signupPhoneRoute);
        messenger.showSnackBar(SnackBar(content: Text(text)));
      }
    }
  }

  /// Trimmed, with runs of spaces made one.
  static String _clean(String? s) => (s ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Western digits from Arabic-Indic or Persian input.
  static String _digits(String s) => s
      .trim()
      .split('')
      .map((ch) {
        final u = ch.codeUnitAt(0);
        if (u >= 0x0660 && u <= 0x0669) return '${u - 0x0660}';
        if (u >= 0x06F0 && u <= 0x06F9) return '${u - 0x06F0}';
        return ch;
      })
      .join();

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;

    return SignupScaffold(
      step: 3,
      title: t.tr('profileTitle'),
      subtitle: Row(
        children: [
          Icon(Icons.check_circle, size: 18, color: c.buy),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              t.tr('phoneVerified', args: {'phone': formatIraqiPhone(widget.phone)}),
              style: TextStyle(color: c.buy, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
      content: [
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The users table keeps first and last name apart.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FieldLabel(
                        label: t.tr('firstName'),
                        child: TextFormField(
                          controller: _firstName,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.givenName],
                          inputFormatters: [LengthLimitingTextInputFormatter(100)],
                          validator: (v) => _clean(v).length < 2 ? t.tr('firstNameRequired') : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FieldLabel(
                        label: t.tr('lastName'),
                        child: TextFormField(
                          controller: _lastName,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.familyName],
                          inputFormatters: [LengthLimitingTextInputFormatter(100)],
                          validator: (v) => _clean(v).length < 2 ? t.tr('lastNameRequired') : null,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: FieldLabel(
                        label: t.tr('gender'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              decoration: _genderMissing
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(AppRadius.control),
                                      border: Border.all(color: c.sell),
                                    )
                                  : null,
                              child: SegmentedToggle<String?>(
                                options: {'male': t.tr('male'), 'female': t.tr('female')},
                                value: _gender,
                                height: 52,
                                goldSelection: true,
                                onChanged: (g) => setState(() {
                                  _gender = g;
                                  _genderMissing = false;
                                }),
                              ),
                            ),
                            if (_genderMissing)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(start: 12, top: 6),
                                child: Text(t.tr('required'), style: TextStyle(fontSize: 12, color: c.sell)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FieldLabel(
                        label: t.tr('age'),
                        child: TextFormField(
                          controller: _age,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]')),
                            LengthLimitingTextInputFormatter(3),
                          ],
                          decoration: const InputDecoration(hintText: '18+'),
                          validator: (v) {
                            final age = int.tryParse(_digits(v ?? ''));
                            if (age == null || age > 100) return t.tr('ageInvalid');
                            if (age < minAge) return t.tr('ageMin');
                            return null;
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                FieldLabel(
                  label: t.tr('password'),
                  helper: t.tr('passwordHint'),
                  child: PasswordField(
                    controller: _password,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.newPassword],
                    onChanged: (_) => setState(() {}),
                    validator: (v) => (v ?? '').length < 8 ? t.tr('passwordMin8') : null,
                  ),
                ),
                const SizedBox(height: 18),
                FieldLabel(
                  label: t.tr('confirmPassword'),
                  child: PasswordField(
                    controller: _confirm,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.newPassword],
                    onChanged: (_) => setState(() {}),
                    onFieldSubmitted: (_) => _submit(),
                    suffix: _confirm.text.isNotEmpty && _confirm.text == _password.text && _password.text.length >= 8
                        ? Icon(Icons.check_circle, size: 20, color: c.buy)
                        : null,
                    validator: (v) => v != _password.text ? t.tr('passwordsDontMatch') : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          InlineNote(text: _error!, error: true),
        ],
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryButton(label: t.tr('createAccount'), busy: _busy, onPressed: _submit),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
              children: [
                TextSpan(text: '${t.tr('agreePrivacyPrefix')} '),
                TextSpan(
                  text: t.tr('privacyPolicy'),
                  style: TextStyle(color: c.goldText, fontWeight: FontWeight.w600),
                  recognizer: _privacyTap,
                ),
                const TextSpan(text: '.'),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
