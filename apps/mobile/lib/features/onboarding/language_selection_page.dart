import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../main.dart';

class LanguageSelectionPage extends StatelessWidget {
  const LanguageSelectionPage({super.key});

  static const _languages = [
    _LangOption('en', 'English', 'Choose your language'),
    _LangOption('ar', 'العربية', 'اختر لغتك'),
    _LangOption('ckb', 'کوردی سۆرانی', 'زمانەکەت هەڵبژێرە'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.ground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AppLogo(size: 110)),
                  const SizedBox(height: 28),
                  Text(
                    'Select language',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: c.text),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'اختر اللغة  ·  زمان هەڵبژێرە',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: c.muted),
                  ),
                  const SizedBox(height: 32),
                  for (final lang in _languages) ...[
                    _LanguageCard(lang: lang, onTap: () => languageProvider.setLocale(Locale(lang.code))),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LangOption {
  final String code;
  final String name;
  final String subtitle;
  const _LangOption(this.code, this.name, this.subtitle);
}

class _LanguageCard extends StatelessWidget {
  final _LangOption lang;
  final VoidCallback onTap;

  const _LanguageCard({required this.lang, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          SymbolAvatar(text: lang.code.toUpperCase(), color: c.goldText, size: 44),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lang.name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 2),
                Text(lang.subtitle, style: TextStyle(fontSize: 13, color: c.muted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, size: 22, color: c.muted),
        ],
      ),
    );
  }
}
