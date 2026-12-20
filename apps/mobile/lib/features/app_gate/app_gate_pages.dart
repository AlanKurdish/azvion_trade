import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../l10n/app_localizations.dart';

/// Opens the store page for this platform.
Future<void> openStore(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Logo, icon, title, text and actions, centred; shared by the two blocking screens.
class _GateScaffold extends StatelessWidget {
  const _GateScaffold({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.children,
    this.footer,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppLogo(size: 96),
                  const SizedBox(height: 28),
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: c.goldSoft, shape: BoxShape.circle),
                    child: Icon(icon, size: 32, color: c.goldText),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.text),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, height: 1.5, color: c.muted),
                  ),
                  const SizedBox(height: 28),
                  ...children,
                  if (footer != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      footer!,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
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

/// Shown to everyone while the admin has maintenance mode on.
class MaintenancePage extends StatefulWidget {
  const MaintenancePage({super.key, required this.config});

  final AppConfig config;

  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    await widget.config.refresh();
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    return _GateScaffold(
      key: const ValueKey('maintenancePage'),
      icon: Icons.construction_rounded,
      title: t.tr('maintenanceTitle'),
      message: widget.config.maintenanceMessage(lang) ?? t.tr('maintenanceBody'),
      children: [
        PrimaryButton(label: t.tr('tryAgain'), icon: Icons.refresh_rounded, busy: _checking, onPressed: _check),
      ],
    );
  }
}

/// Shown when this version is older than the released one and force update is on.
class UpdateRequiredPage extends StatelessWidget {
  const UpdateRequiredPage({super.key, required this.config});

  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final url = config.storeUrl;
    return _GateScaffold(
      key: const ValueKey('updateRequiredPage'),
      icon: Icons.system_update_rounded,
      title: t.tr('updateRequiredTitle'),
      message: t.tr('updateRequiredBody'),
      footer: t.tr('versionCompare', args: {'current': config.version, 'latest': config.releasedVersion ?? '-'}),
      children: [
        if (url != null)
          PrimaryButton(label: t.tr('updateNow'), icon: Icons.download_rounded, onPressed: () => openStore(url))
        else
          InlineNote(text: t.tr('updateFromStore')),
      ],
    );
  }
}

/// A slim notice over the prices-only screens when a newer version is out but
/// the update is not forced: this version shows prices only until updated.
class UpdateAvailableBanner extends StatelessWidget {
  const UpdateAvailableBanner({super.key, required this.config});

  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final url = config.storeUrl;
    return Material(
      key: const ValueKey('updateBanner'),
      color: c.goldSoft,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(Icons.system_update_rounded, size: 20, color: c.goldText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t.tr('updateAvailableBanner'),
                  style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w600, color: c.text),
                ),
              ),
              if (url != null)
                TextButton(
                  onPressed: () => openStore(url),
                  child: Text(
                    t.tr('updateNow'),
                    style: TextStyle(color: c.goldText, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
