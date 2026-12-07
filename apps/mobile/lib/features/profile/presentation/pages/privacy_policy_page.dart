import 'package:flutter/material.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/profile_datasource.dart';

/// The privacy policy text from the server. Used by the profile pages and
/// the signup form.
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: Text(t.tr('privacyPolicy'))),
      body: FutureBuilder<String>(
        future: sl<ProfileDatasource>().getPrivacyPolicy(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Text(
              snapshot.data ?? t.tr('noPrivacyPolicy'),
              style: TextStyle(fontSize: 15, height: 1.65, color: c.text.withValues(alpha: 0.85)),
            ),
          );
        },
      ),
    );
  }
}
