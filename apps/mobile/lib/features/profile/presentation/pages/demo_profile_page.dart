import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/currency/currency_switch.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../main.dart';
import 'privacy_policy_page.dart';

/// Profile page shown when the backend has toggled demo mode on.
/// No login, no balance, no edit — only theme, language, privacy policy, version.
class DemoProfilePage extends StatelessWidget {
  const DemoProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            PageHeader(title: t.tr('profile'), padding: const EdgeInsetsDirectional.fromSTEB(4, 16, 0, 16)),

            // Simple branded card (no account info)
            AppCard(
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.gold, shape: BoxShape.circle),
                    child: Icon(Icons.candlestick_chart, size: 28, color: c.onGold),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      t.tr('appName'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.text),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            SectionLabel(t.tr('settings')),
            SettingsGroupWithCurrency(
              before: const [_ThemeRow(), _LanguageRow()],
              after: [
                SettingsRow(
                  icon: Icons.shield_outlined,
                  title: t.tr('privacyPolicy'),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()),
                    );
                  },
                ),
                SettingsRow(
                  icon: Icons.info_outline,
                  title: t.tr('appVersion'),
                  value: appConfig.version,
                ),
              ],
            ),

            const SizedBox(height: 24),

            // Made by footer
            GestureDetector(
              onTap: () => launchUrl(
                Uri.parse('https://www.eaaktech.com'),
                mode: LaunchMode.externalApplication,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.code, size: 14, color: c.muted),
                    const SizedBox(width: 6),
                    Text('${AppLocalizations.of(context).tr('madeBy')} ', style: TextStyle(fontSize: 12, color: c.muted)),
                    Text(
                      'eaaktech.com',
                      style: TextStyle(
                        fontSize: 12,
                        color: c.goldText,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: c.goldText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Helpers (copies so the demo page stays self-contained) ---

/// Theme row with a Dark / Light toggle.
class _ThemeRow extends StatelessWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final isDark = context.isDark;
    final current = isDark ? ThemeMode.dark : ThemeMode.light;
    return SettingsRow(
      icon: isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
      title: t.tr('theme'),
      trailing: SizedBox(
        width: 156,
        child: SegmentedToggle<ThemeMode>(
          options: {ThemeMode.dark: t.tr('dark'), ThemeMode.light: t.tr('light')},
          value: current,
          height: 38,
          onChanged: (mode) {
            // Same as before: flip between light and dark.
            if (mode != current) {
              themeNotifier.value = isDark ? ThemeMode.light : ThemeMode.dark;
            }
          },
        ),
      ),
    );
  }
}

/// Language row; opens a sheet with the three app languages.
class _LanguageRow extends StatelessWidget {
  const _LanguageRow();

  static const _languages = {'en': 'English', 'ar': 'العربية', 'ckb': 'کوردی'};

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final code = languageProvider.locale.languageCode;
    return SettingsRow(
      icon: Icons.language,
      title: t.tr('language'),
      value: _languages[code] ?? code,
      onTap: () => _pick(context, code),
    );
  }

  void _pick(BuildContext context, String current) {
    final c = context.colors;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: SettingsGroup(
            children: [
              for (final entry in _languages.entries)
                SettingsRow(
                  icon: Icons.language,
                  title: entry.value,
                  trailing: entry.key == current ? Icon(Icons.check_rounded, color: c.goldText, size: 20) : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    languageProvider.setLocale(Locale(entry.key));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
