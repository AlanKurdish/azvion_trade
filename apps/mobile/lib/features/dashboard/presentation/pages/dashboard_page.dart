import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../bloc/dashboard_bloc.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/websocket_client.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../debit_cards/presentation/debit_cards_page.dart';
import '../../../gold_prices/presentation/gold_prices_page.dart';
import '../../../wallet/presentation/wallet_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final WebSocketClient _wsClient = sl<WebSocketClient>();
  final ApiClient _apiClient = sl<ApiClient>();
  int _onlineCount = 0;
  StreamSubscription? _onlineSub;
  StreamSubscription? _priceSub;
  final Map<String, int> _symbolTradeMode = {};
  bool get _isMarketOpen => _symbolTradeMode.isNotEmpty && _symbolTradeMode.values.any((m) => m == 4);

  // Slideshow
  List<Map<String, dynamic>> _slides = [];
  int _currentSlide = 0;
  final PageController _pageController = PageController();
  Timer? _autoSlideTimer;

  // Active debit cards
  List<Map<String, dynamic>> _activeCards = [];
  Timer? _cardsTimer;

  @override
  void initState() {
    super.initState();
    _onlineSub = _wsClient.on('online:count').listen((data) {
      if (data is Map && data['count'] != null) {
        setState(() => _onlineCount = data['count'] as int);
      }
    });
    _priceSub = _wsClient.on('price:update').listen((data) {
      if (data is Map<String, dynamic> && data['symbol'] != null && data['tradeMode'] != null) {
        setState(() {
          _symbolTradeMode[data['symbol'] as String] = (data['tradeMode'] as num).toInt();
        });
      }
    });
    _loadSlides();
    _loadCards();
    // Re-render every 30 s so the countdown stays roughly accurate.
    _cardsTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadCards() async {
    try {
      final res = await _apiClient.dio.get(ApiConstants.myDebitCards);
      if (mounted) {
        setState(() => _activeCards = (res.data as List).cast<Map<String, dynamic>>());
      }
    } catch (_) {
      // Older backend or no cards yet — silently ignore.
    }
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _resolveImageUrl(String url) {
    if (url.startsWith('http')) return url;
    return '${ApiConstants.host}$url';
  }

  Future<void> _loadSlides() async {
    try {
      final response = await _apiClient.dio.get('/slideshow');
      final data = response.data as List;
      setState(() {
        _slides = data.cast<Map<String, dynamic>>();
      });
      if (_slides.length > 1) {
        _autoSlideTimer = Timer.periodic(const Duration(seconds: 4), (_) {
          if (_pageController.hasClients) {
            final next = (_currentSlide + 1) % _slides.length;
            _pageController.animateToPage(next, duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _onlineSub?.cancel();
    _priceSub?.cancel();
    _autoSlideTimer?.cancel();
    _cardsTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return BlocProvider(
      create: (_) => sl<DashboardBloc>()..add(LoadDashboard()),
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: t.tr('dashboard'),
                trailing: StatusPill(
                  label: '$_onlineCount ${t.tr('online')}',
                  color: _onlineCount > 0 ? c.buy : c.muted,
                  dot: true,
                ),
              ),
              Expanded(
                child: BlocBuilder<DashboardBloc, DashboardState>(
                  builder: (context, state) {
                    if (state is DashboardLoading) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (state is DashboardError) {
                      return EmptyState(icon: Icons.error_outline, title: state.message);
                    }
                    if (state is DashboardLoaded) {
                      return RefreshIndicator(
                        onRefresh: () async {
                          context.read<DashboardBloc>().add(LoadDashboard());
                          await Future.wait([_loadSlides(), _loadCards()]);
                        },
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            _buildBalanceCard(context, state),
                            const SizedBox(height: 12),
                            _buildMarketStatusCard(),
                            const SizedBox(height: 12),
                            _buildGoldPricesCard(),
                            if (_slides.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildSlideshow(),
                            ],
                            const SizedBox(height: 12),
                            _buildStatsRow(state),
                            const SizedBox(height: 12),
                            _buildDebitCardsSection(context),
                            const SizedBox(height: 12),
                            _buildClosedCard(state),
                          ],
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

  Widget _buildSlideshow() {
    final c = context.colors;
    return Column(
      children: [
        SizedBox(
          height: 160,
          child: PageView.builder(
            controller: _pageController,
            itemCount: _slides.length,
            onPageChanged: (i) => setState(() => _currentSlide = i),
            itemBuilder: (context, index) {
              final slide = _slides[index];
              final hasTitle = slide['title'] != null && slide['title'].toString().isNotEmpty;
              final hasDesc = slide['description'] != null && slide['description'].toString().isNotEmpty;
              final link = slide['link']?.toString() ?? '';
              return GestureDetector(
                onTap: link.isNotEmpty ? () => _openLink(link) : null,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: c.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        _resolveImageUrl(slide['imageUrl'] ?? ''),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: c.raised,
                          child: Center(child: Icon(Icons.image_outlined, color: c.muted, size: 40)),
                        ),
                      ),
                      if (hasTitle || hasDesc)
                        Positioned(
                          bottom: 0, left: 0, right: 0,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            // Scrim over a photo: dark and white in both themes.
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (hasTitle)
                                  Text(
                                    slide['title'],
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                                  ),
                                if (hasDesc)
                                  Text(
                                    slide['description'],
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (_slides.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_slides.length, (i) {
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: _currentSlide == i ? 20 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: _currentSlide == i ? c.gold : c.border,
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildBalanceCard(BuildContext context, DashboardLoaded state) {
    final t = AppLocalizations.of(context);
    final colors = context.colors;
    final bonus = _activeCards.fold<double>(
      0,
      (sum, c) => sum + (double.tryParse(c['bonusAmount']?.toString() ?? '0') ?? 0),
    );
    final effective = state.balance + bonus;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.hero),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [colors.gold, Color.lerp(colors.gold, colors.onGold, 0.14)!],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.tr('accountBalance'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.onGold.withValues(alpha: 0.72)),
                ),
              ),
              InkWell(
                onTap: _openWallet,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.tr('wallet'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.onGold),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: colors.onGold),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '\$${effective.toStringAsFixed(2)}',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: colors.onGold,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (bonus > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.onGold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.credit_card, size: 14, color: colors.onGold),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${t.tr('bonusBalance')}: +\$${bonus.toStringAsFixed(2)}',
                      style: TextStyle(color: colors.onGold, fontWeight: FontWeight.w600, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _heroButton(
                  icon: Icons.south_west_rounded,
                  label: t.tr('deposit'),
                  filled: true,
                  onTap: () => _openWallet(WalletAction.deposit),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _heroButton(
                  icon: Icons.north_east_rounded,
                  label: t.tr('withdraw'),
                  onTap: () => _openWallet(WalletAction.withdraw),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openWallet([WalletAction? action]) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => WalletPage(startWith: action)));
  }

  /// Deposit / Withdraw on the gold card: graphite fill, or a graphite outline.
  Widget _heroButton({required IconData icon, required String label, required VoidCallback onTap, bool filled = false}) {
    final c = context.colors;
    final fg = filled ? c.gold : c.onGold;
    return Material(
      color: filled ? c.onGold : c.onGold.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        side: filled ? BorderSide.none : BorderSide(color: c.onGold.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14.5)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGoldPricesCard() {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GoldPricesPage())),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: c.goldSoft, borderRadius: BorderRadius.circular(AppRadius.tile)),
            child: Icon(Icons.diamond_outlined, color: c.goldText, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.tr('goldPrices'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: c.text)),
                const SizedBox(height: 2),
                Text(t.tr('goldPricesTeaser'), style: TextStyle(fontSize: 12.5, color: c.muted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.muted),
        ],
      ),
    );
  }

  Widget _buildDebitCardsSection(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.credit_card, color: c.goldText, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.tr('debitCards'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: c.text),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DebitCardsPage()),
                  );
                  _loadCards();
                },
                child: Text(t.tr('buyCard')),
              ),
            ],
          ),
          if (_activeCards.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4, end: 8),
              child: Text(t.tr('noActiveCards'), style: TextStyle(color: c.muted, fontSize: 13)),
            )
          else
            ..._activeCards.map((m) {
              final card = m['debitCard'] as Map<String, dynamic>;
              final bonus = double.tryParse(m['bonusAmount']?.toString() ?? '0') ?? 0;
              final pct = double.tryParse(m['percentage']?.toString() ?? '0') ?? 0;
              final expiresAt = DateTime.tryParse(m['expiresAt']?.toString() ?? '');
              final remaining = expiresAt == null
                  ? '—'
                  : (() {
                      final mins = expiresAt.difference(DateTime.now()).inMinutes;
                      if (mins <= 0) return 'expired';
                      final h = mins ~/ 60;
                      final mm = mins % 60;
                      if (h > 0) return '${h}h ${mm}m';
                      return '${mm}m';
                    })();
              final isLow = remaining != 'expired' && (expiresAt?.difference(DateTime.now()).inMinutes ?? 99) < 60;
              final timeColor = isLow ? c.warning : c.buy;
              return Container(
                margin: const EdgeInsetsDirectional.only(top: 8, end: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                ),
                child: Row(
                  children: [
                    SymbolAvatar(icon: Icons.credit_card, color: c.goldText, size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card['nameEn']?.toString() ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: c.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${pct.toStringAsFixed(0)}%  •  +\$${bonus.toStringAsFixed(2)}',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: c.goldText, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.access_time, size: 14, color: timeColor),
                    const SizedBox(width: 4),
                    Text(
                      remaining,
                      style: TextStyle(fontSize: 12, color: timeColor, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildMarketStatusCard() {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final isOpen = _isMarketOpen;
    final hasData = _symbolTradeMode.isNotEmpty;
    final color = hasData ? (isOpen ? c.buy : c.sell) : c.muted;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 10, height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: hasData ? [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)] : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              hasData
                  ? (isOpen ? t.tr('marketOpen') : t.tr('marketClosed'))
                  : t.tr('waitingMarketData'),
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: hasData ? color : c.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow(DashboardLoaded state) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final isProfit = state.monthlyPnl >= 0;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _StatCard(
              icon: Icons.show_chart,
              iconColor: c.pnl(state.monthlyPnl),
              label: t.tr('monthlyPnl'),
              value: '${isProfit ? '+' : ''}\$${state.monthlyPnl.toStringAsFixed(2)}',
              valueColor: isProfit ? c.buy : c.sell,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StatCard(
              icon: Icons.trending_up,
              iconColor: c.goldText,
              label: t.tr('openTrades'),
              value: '${state.openTradesCount}',
              valueColor: c.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClosedCard(DashboardLoaded state) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return AppCard(
      child: Row(
        children: [
          SymbolAvatar(icon: Icons.history, color: c.silver, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.tr('thisMonth'), style: TextStyle(fontSize: 13, color: c.muted)),
                const SizedBox(height: 2),
                Text(
                  '${state.closedTradesCount} ${t.tr('closedTrades')}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One figure with a label, for the 2-up row.
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(height: 10),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: valueColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
