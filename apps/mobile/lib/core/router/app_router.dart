import 'dart:async';
import 'package:flutter/material.dart';
import '../di/injection.dart';
import '../network/websocket_client.dart';
import '../../features/gold_prices/presentation/gold_prices_page.dart';
import '../../features/trade/presentation/pages/symbols_page.dart';
import '../../features/positions/presentation/pages/positions_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/blog/presentation/blog_page.dart';
import '../../l10n/app_localizations.dart';

// Global key to control tab switching from anywhere
final mainShellKey = GlobalKey<MainShellState>();

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => MainShellState();
}

class MainShellState extends State<MainShell> with WidgetsBindingObserver {
  /// Home, the products, comes first. Other pages open the tabs by their number:
  /// 0 Home, 1 Markets, 2 Positions, 3 Blog, 4 Profile.
  int _currentIndex = 0;
  final WebSocketClient _wsClient = sl<WebSocketClient>();
  StreamSubscription? _tradeOpenedSub;

  /// Goes up to build the positions page anew. The other pages reload themselves.
  int _positionsRefresh = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Reconnect WebSocket with auth token
    _wsClient.disconnect();
    _wsClient.connect();

    // When a trade is opened, switch to positions tab and refresh
    _tradeOpenedSub = _wsClient.on('trade:opened').listen((_) {
      setState(() {
        _currentIndex = 2; // Switch to Positions tab
        _positionsRefresh++;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tradeOpenedSub?.cancel();
    super.dispose();
  }

  /// Resume the WebSocket whenever the app comes back from background.
  /// Android often pauses or kills the underlying socket after a long
  /// idle period; the built-in 50-attempt auto-reconnect will have given
  /// up by then, so we kick it back to life manually here.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      if (!_wsClient.isConnected) {
        // ignore: avoid_print
        print('[lifecycle] resumed → WS not connected, reconnecting');
        _wsClient.connect();
      }
      // Trades may have been opened or closed meanwhile.
      if (mounted) setState(() => _positionsRefresh++);
    }
  }

  /// Switch to a specific tab programmatically
  void switchToTab(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const GoldPricesPage(),
          const SymbolsPage(),
          PositionsPage(key: ValueKey('pos_$_positionsRefresh')),
          const BlogPage(),
          const ProfilePage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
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
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: t.tr('navPositions'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.article_outlined),
            selectedIcon: const Icon(Icons.article),
            label: t.tr('navBlog'),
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
