import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../bloc/auth_bloc.dart';
import '../signup_support.dart';
import 'signup_phone_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    context.read<AuthBloc>().add(AuthLoginRequested(
          phone: _phoneController.text.trim(),
          password: _passwordController.text,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;

    return Scaffold(
      // This Scaffold sits inside _GuestShell's Scaffold + IndexedStack.
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: BlocListener<AuthBloc, AuthState>(
          listener: (context, state) {
            if (state is AuthError) {
              final m = state.message;
              final String text;
              if (m.contains('Invalid credentials') || m.contains('Unauthorized')) {
                text = t.tr('wrongCredentials');
              } else if (m.contains('ThrottlerException') || m.contains('Too Many Requests')) {
                text = t.tr('err_rate_limited');
              } else if (m == 'Connection error') {
                text = t.tr('err_connection');
              } else {
                text = m;
              }
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
            }
          },
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Form(
                      key: _formKey,
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 32),
                            const Center(child: AppLogo(size: 96)),
                            const SizedBox(height: 28),
                            Text(
                              t.tr('welcomeBack'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: c.text),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              t.tr('signInSubtitle'),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 15, color: c.muted),
                            ),
                            const SizedBox(height: 32),
                            FieldLabel(
                              label: t.tr('phoneNumber'),
                              child: TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                textDirection: TextDirection.ltr,
                                autofillHints: const [AutofillHints.telephoneNumber, AutofillHints.username],
                                decoration: const InputDecoration(
                                  hintText: '0750 123 4567',
                                  prefixIcon: Icon(Icons.phone_outlined, size: 20),
                                ),
                                validator: (v) => (v ?? '').trim().isEmpty ? t.tr('required') : null,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FieldLabel(
                              label: t.tr('password'),
                              child: PasswordField(
                                controller: _passwordController,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                onFieldSubmitted: (_) => _submit(),
                                validator: (v) => (v ?? '').isEmpty ? t.tr('required') : null,
                              ),
                            ),
                            const SizedBox(height: 24),
                            BlocBuilder<AuthBloc, AuthState>(
                              builder: (context, state) => PrimaryButton(
                                label: t.tr('signIn'),
                                busy: state is AuthLoading,
                                onPressed: _submit,
                              ),
                            ),
                            const SizedBox(height: 28),
                            Row(
                              children: [
                                Expanded(child: Divider(color: c.border)),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(t.tr('newToApp'), style: TextStyle(fontSize: 13, color: c.muted)),
                                ),
                                Expanded(child: Divider(color: c.border)),
                              ],
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton(
                              onPressed: () => openSignup(context, const SignupPhonePage()),
                              child: Text(t.tr('createAccount')),
                            ),
                            const SizedBox(height: 36),
                            Text(
                              'Powered by www.eaaktech.com',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11, letterSpacing: 0.5, color: c.muted.withValues(alpha: 0.7)),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
