import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter_bloc/flutter_bloc.dart';
// flutter_localizations imported via app_localizations.dart
import 'core/config/app_config.dart';
import 'core/di/injection.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/auth/presentation/pages/login_page.dart';
import 'features/gold_prices/presentation/gold_prices_page.dart';
import 'features/trade/presentation/pages/symbols_page.dart';
import 'features/profile/presentation/pages/demo_profile_page.dart';
import 'features/app_gate/app_gate_pages.dart';
import 'features/onboarding/language_selection_page.dart';
import 'features/onboarding/splash_screen.dart';
import 'core/network/websocket_client.dart';
import 'l10n/app_localizations.dart';
import 'l10n/language_provider.dart';

final languageProvider = LanguageProvider();
final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);

/// DEBUG-ONLY: some dev machines run antivirus (e.g. Norton "Web/Mail Shield")
/// that intercepts HTTPS and re-signs certificates with a local root CA the
/// Android emulator doesn't trust — causing CERTIFICATE_VERIFY_FAILED. Accepting
/// those lets the app be tested on an emulator behind such a proxy. This class
/// is only ever installed under `kDebugMode`, so release/Play Store builds keep
/// full certificate verification.
class _DevHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode && !kIsWeb) {
    HttpOverrides.global = _DevHttpOverrides();
  }
  initDependencies();
  // Fire-and-forget config load — UI waits on `appConfig.isLoaded` below
  appConfig.load();
  runApp(const AzinApp());
}

class AzinApp extends StatefulWidget {
  const AzinApp({super.key});

  @override
  State<AzinApp> createState() => _AzinAppState();
}

class _AzinAppState extends State<AzinApp> with WidgetsBindingObserver {
  bool _splashDone = false;

  /// Checks the admin's app settings every few minutes while the app is open,
  /// so maintenance or a new released version reaches it without a restart.
  Timer? _configPoll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    languageProvider.addListener(() => setState(() {}));
    themeNotifier.addListener(() => setState(() {}));
    appConfig.addListener(() => setState(() {}));
    _configPoll = Timer.periodic(const Duration(minutes: 3), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) appConfig.refresh();
    });
  }

  @override
  void dispose() {
    _configPoll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back in the foreground: pick up maintenance, force update or a new
  /// released version the admin set meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) appConfig.refresh();
  }

  /// The app shell for the screens outside the logged-in flow. Keyed by mode,
  /// so switching mode (prices only to maintenance, say) drops any page that
  /// was open on top instead of leaving it over the new screen.
  Widget _plainApp(Locale locale, bool isRtl, Widget home) {
    return MaterialApp(
      key: ValueKey(appConfig.mode),
      title: 'Azne Jewelry',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightThemeFor(locale.languageCode),
      darkTheme: AppTheme.darkThemeFor(locale.languageCode),
      themeMode: themeNotifier.value,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.allDelegates,
      builder: (context, child) {
        return Directionality(textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr, child: child!);
      },
      home: home,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Wait for language provider to load from storage
    if (!languageProvider.isLoaded) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    // Show the splash on every launch, and keep it up until the app settings
    // are in, so a build the admin has not released never flashes trading.
    if (!_splashDone || !appConfig.isLoaded) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: SplashScreen(onComplete: () => setState(() => _splashDone = true)),
      );
    }

    // Show language selection on first launch
    if (!languageProvider.hasChosenLanguage) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: const LanguageSelectionPage(),
      );
    }

    final locale = languageProvider.locale;
    final isRtl = AppLocalizations.rtlLanguages.contains(locale.languageCode);

    // The admin panel's settings and this build's version decide the mode:
    // maintenance, update required, prices only (demo), or full trading.
    switch (appConfig.mode) {
      case AppMode.maintenance:
        return _plainApp(locale, isRtl, MaintenancePage(config: appConfig));
      case AppMode.updateRequired:
        return _plainApp(locale, isRtl, UpdateRequiredPage(config: appConfig));
      case AppMode.demo:
        // No login, only prices and a minimal profile.
        return _plainApp(locale, isRtl, const DemoShell());
      case AppMode.full:
        break;
    }
    return BlocProvider(
      create: (_) => sl<AuthBloc>()..add(AuthCheckStatus()),
      child: MaterialApp(
        title: 'Azne Jewelry',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightThemeFor(locale.languageCode),
        darkTheme: AppTheme.darkThemeFor(locale.languageCode),
        themeMode: themeNotifier.value,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.allDelegates,
        builder: (context, child) {
          return Directionality(textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr, child: child!);
        },
        home: BlocConsumer<AuthBloc, AuthState>(
          listener: (context, state) {},
          buildWhen: (previous, current) {
            // Don't rebuild shells on AuthError or AuthLoading — only on actual auth transitions
            if (current is AuthError || current is AuthLoading) return false;
            return true;
          },
          builder: (context, state) {
            if (state is AuthInitial) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            if (state is AuthAuthenticated) {
              return MainShell(key: mainShellKey);
            }
            return const GuestShell();
          },
        ),
      ),
    );
  }
}

/// Guest shell: the products and the markets (both public), and the sign-in page.
class GuestShell extends StatefulWidget {
  const GuestShell({super.key});

  @override
  State<GuestShell> createState() => _GuestShellState();
}

class _GuestShellState extends State<GuestShell> with WidgetsBindingObserver {
  int _index = 0; // the products
  final WebSocketClient _ws = sl<WebSocketClient>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Connect WebSocket for live prices (guest mode, no token)
    _ws.connect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Reconnect the WebSocket when the app comes back from background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && !_ws.isConnected) {
      _ws.connect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final pages = const [GoldPricesPage(), SymbolsPage(), LoginPage()];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: t.tr('home'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.candlestick_chart_outlined),
            selectedIcon: const Icon(Icons.candlestick_chart),
            label: t.tr('markets'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.login_outlined),
            selectedIcon: const Icon(Icons.login),
            label: t.tr('signIn'),
          ),
        ],
      ),
    );
  }
}

/// Demo shell: prices only, for any version other than the released one.
/// The products, the markets and a minimal profile (theme, language, privacy).
/// No login, no trading, no user-specific buttons. An older version also gets
/// a notice that an update is out.
class DemoShell extends StatefulWidget {
  const DemoShell({super.key});

  @override
  State<DemoShell> createState() => _DemoShellState();
}

class _DemoShellState extends State<DemoShell> with WidgetsBindingObserver {
  int _index = 0;
  final WebSocketClient _ws = sl<WebSocketClient>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Connect WebSocket for live prices (no auth token)
    _ws.connect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Reconnect the WebSocket when the app comes back from background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && !_ws.isConnected) {
      _ws.connect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final pages = const [GoldPricesPage(), SymbolsPage(), DemoProfilePage()];

    return Scaffold(
      body: ListenableBuilder(
        listenable: appConfig,
        builder: (context, child) {
          if (!appConfig.updateAvailable) return child!;
          return Column(
            children: [
              UpdateAvailableBanner(config: appConfig),
              // The banner already sits below the status bar.
              Expanded(
                child: MediaQuery.removePadding(context: context, removeTop: true, child: child!),
              ),
            ],
          );
        },
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: t.tr('home'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.candlestick_chart_outlined),
            selectedIcon: const Icon(Icons.candlestick_chart),
            label: t.tr('markets'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: t.tr('navProfile'),
          ),
        ],
      ),
    );
  }
}
