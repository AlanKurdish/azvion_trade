import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../bloc/profile_bloc.dart';
import '../widgets/account_section.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/currency/currency_switch.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../main.dart';
import 'privacy_policy_page.dart';
import '../../../dashboard/presentation/bloc/dashboard_bloc.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => sl<ProfileBloc>()..add(LoadProfile())),
        BlocProvider(create: (_) => sl<DashboardBloc>()..add(LoadDashboard())),
      ],
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PageHeader(title: t.tr('profile')),
              Expanded(
                child: BlocBuilder<ProfileBloc, ProfileState>(
                  builder: (context, state) {
                    if (state is ProfileLoading) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (state is ProfileLoaded || state is ProfileUpdated) {
                      final profile = state is ProfileLoaded ? state.profile : (state as ProfileUpdated).profile;
                      return _ProfileContent(profile: profile);
                    }
                    if (state is ProfileError) {
                      return EmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: t.tr('profileLoadFailed'),
                        action: OutlinedButton(
                          onPressed: () => context.read<ProfileBloc>().add(LoadProfile()),
                          child: Text(t.tr('retry')),
                        ),
                      );
                    }
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileContent extends StatefulWidget {
  final Map<String, dynamic> profile;
  const _ProfileContent({required this.profile});

  @override
  State<_ProfileContent> createState() => _ProfileContentState();
}

class _ProfileContentState extends State<_ProfileContent> with WidgetsBindingObserver {
  final _account = GlobalKey<AccountSectionState>();

  Map<String, dynamic> get profile => widget.profile;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A deposit may have been approved while the app was in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _reload() async {
    context.read<ProfileBloc>().add(LoadProfile());
    context.read<DashboardBloc>().add(LoadDashboard());
    await _account.currentState?.loadCards();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final firstName = profile['firstName'] ?? '';
    final lastName = profile['lastName'] ?? '';
    final fullName = '$firstName $lastName'.trim();
    final phone = profile['phone'] ?? '';
    final balance = double.tryParse('${profile['balance']?['amount']}') ?? 0;
    final initials = (firstName.isNotEmpty ? firstName[0] : '') + (lastName.isNotEmpty ? lastName[0] : '');

    // Gender and age are only present on accounts made with phone signup.
    final gender = profile['gender']?.toString().toLowerCase();
    final age = profile['age'];
    final details = [
      if (gender == 'male' || gender == 'female') t.tr(gender!),
      if (age != null) '${t.tr('age')} $age',
    ].join(' · ');

    return RefreshIndicator(
      color: c.gold,
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Identity
          AppCard(
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.gold, shape: BoxShape.circle),
                  child: Text(
                    initials.isNotEmpty ? initials.toUpperCase() : '?',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.onGold),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullName.isNotEmpty ? fullName : t.tr('profile'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.text),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            phone,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(fontSize: 14, color: c.muted),
                          ),
                          if (phone.isNotEmpty) StatusPill(label: t.tr('verified'), color: c.buy),
                        ],
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(details, style: TextStyle(fontSize: 13, color: c.muted)),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: t.tr('editProfile'),
                  icon: Icon(Icons.edit_outlined, size: 20, color: c.goldText),
                  onPressed: () => _showEditSheet(context, profile),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          AccountSection(key: _account, balance: balance),

          const SizedBox(height: 20),
          SectionLabel(t.tr('settings')),
          SettingsGroupWithCurrency(
            before: const [_ThemeRow(), _LanguageRow()],
            after: [
              SettingsRow(
                icon: Icons.shield_outlined,
                title: t.tr('privacyPolicy'),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()));
                },
              ),
              SettingsRow(icon: Icons.info_outline, title: t.tr('appVersion'), value: appConfig.version),
            ],
          ),

          const SizedBox(height: 20),

          // Logout
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.sell,
              side: BorderSide(color: c.sell.withValues(alpha: 0.45)),
            ),
            icon: const Icon(Icons.logout, size: 20),
            label: Text(t.tr('logout')),
            onPressed: () {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(t.tr('logout')),
                  content: Text(t.tr('logoutConfirm')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: TextButton.styleFrom(foregroundColor: c.muted),
                      child: Text(t.tr('cancel')),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        context.read<AuthBloc>().add(AuthLogoutRequested());
                      },
                      style: TextButton.styleFrom(foregroundColor: c.sell),
                      child: Text(t.tr('logout')),
                    ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 24),

          // Made by footer
          const _MadeByFooter(),
        ],
      ),
    );
  }

  void _showEditSheet(BuildContext context, Map<String, dynamic> profile) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final firstNameCtrl = TextEditingController(text: profile['firstName'] ?? '');
    final lastNameCtrl = TextEditingController(text: profile['lastName'] ?? '');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.tr('editProfile'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.text),
            ),
            const SizedBox(height: 20),
            FieldLabel(
              label: t.tr('firstName'),
              child: TextField(controller: firstNameCtrl, textCapitalization: TextCapitalization.words),
            ),
            const SizedBox(height: 14),
            FieldLabel(
              label: t.tr('lastName'),
              child: TextField(controller: lastNameCtrl, textCapitalization: TextCapitalization.words),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(t.tr('cancel'))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      context.read<ProfileBloc>().add(
                        UpdateProfile(firstName: firstNameCtrl.text.trim(), lastName: lastNameCtrl.text.trim()),
                      );
                      Navigator.pop(ctx);
                    },
                    child: Text(t.tr('save')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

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

class _MadeByFooter extends StatelessWidget {
  const _MadeByFooter();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: () => launchUrl(Uri.parse('https://www.eaaktech.com'), mode: LaunchMode.externalApplication),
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
    );
  }
}
