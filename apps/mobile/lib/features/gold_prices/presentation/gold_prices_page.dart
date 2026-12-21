import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_errors.dart';
import '../../../core/network/websocket_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../data/gold_price_board.dart';
import '../data/gold_prices_datasource.dart';

/// "1,250,000" or "85.50": whole prices without decimals.
String formatGoldPrice(double v) {
  final whole = v == v.roundToDouble();
  final fixed = v.toStringAsFixed(whole ? 0 : 2);
  final parts = fixed.split('.');
  final grouped = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return parts.length > 1 ? '$grouped.${parts[1]}' : grouped;
}

/// "21K" from a group name such as "Gold 21K", stamped on the drawn bar when a price has no picture.
String? karatOf(String name) {
  final m =
      RegExp(r'(\d{1,2})\s*(?:k|kt|karat)(?![a-z])', caseSensitive: false).firstMatch(name) ??
      RegExp(r'(?:^|\D)(24|22|21|18|14)(?!\d)').firstMatch(name);
  return m == null ? null : '${m.group(1)}K';
}

/// "1 price", "2 prices"; Arabic has its own words for one, two and eleven or more.
String _countText(AppLocalizations t, int n) => switch (n) {
  1 => t.tr('goldItemsCountOne'),
  2 => t.tr('goldItemsCountTwo'),
  >= 11 => t.tr('goldItemsCountMany', args: {'n': '$n'}),
  _ => t.tr('goldItemsCount', args: {'n': '$n'}),
};

String _absolute(String url) => url.startsWith('http') ? url : '${ApiConstants.host}$url';

String _updatedText(AppLocalizations t, DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return t.tr('goldUpdatedNow');
  if (d.inHours < 1) return t.tr('goldUpdatedMinutes', args: {'n': '${d.inMinutes}'});
  if (d.inDays < 1) return t.tr('goldUpdatedHours', args: {'n': '${d.inHours}'});
  String two(int n) => n.toString().padLeft(2, '0');
  return t.tr('goldUpdatedOn', args: {'date': '${at.year}-${two(at.month)}-${two(at.day)}'});
}

DateTime? _later(DateTime? a, DateTime? b) => a == null || (b != null && b.isAfter(a)) ? b : a;

/// The admin's picture on top, a bar of group tabs, then every price as a product card.
class GoldPricesPage extends StatefulWidget {
  const GoldPricesPage({super.key, this.datasource, this.events});

  final GoldPricesDatasource? datasource;

  /// The server's events by name; the app's own connection when left out.
  final Stream<dynamic> Function(String event)? events;

  @override
  State<GoldPricesPage> createState() => _GoldPricesPageState();
}

class _GoldPricesPageState extends State<GoldPricesPage> with WidgetsBindingObserver {
  late final GoldPricesDatasource _data = widget.datasource ?? sl<GoldPricesDatasource>();
  final _board = GoldPriceBoard();
  final _subs = <StreamSubscription<dynamic>>[];
  GoldPricesData? _page;
  Object? _error;
  bool _loading = true;

  /// The selected group tab; null shows every group.
  String? _groupId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    final events = widget.events ?? (sl.isRegistered<WebSocketClient>() ? sl<WebSocketClient>().on : null);
    if (events != null) {
      _subs.add(events('gold:updated').listen((_) => _load()));
      _subs.add(events('gold:prices').listen(_board.receive));
      // Changes made while the connection was down were not heard.
      _subs.add(events('connected').listen((_) => _load()));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Changes made while the app was in the background were not heard.
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final sub in _subs) {
      sub.cancel();
    }
    _board.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final page = await _data.load();
      if (!mounted) return;
      _board.load(page);
      setState(() {
        _page = page;
        _error = null;
        _loading = false;
        // The selected group may have been hidden or deleted meanwhile.
        if (!page.groups.any((g) => g.id == _groupId)) _groupId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_page == null) _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final page = _page;
    if (_loading || page == null) {
      return Scaffold(
        appBar: AppBar(title: Text(t.tr('goldPrices'))),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.cloud_off_outlined,
                title: t.tr('goldLoadFailed'),
                message: _error == null ? null : apiErrorText(t, _error!),
                action: OutlinedButton(
                  onPressed: () {
                    setState(() => _loading = true);
                    _load();
                  },
                  child: Text(t.tr('retry')),
                ),
              ),
      );
    }

    final lang = Localizations.localeOf(context).languageCode;
    final media = MediaQuery.of(context);
    final shown = _groupId == null ? page.groups : page.groups.where((g) => g.id == _groupId).toList();

    // Grid geometry: two columns on phones, more on wider screens. Cards are tall:
    // the picture fills them and the text sits on the lower part, which grows with
    // the user's text size so names and prices never clip.
    const side = 16.0, gap = 12.0;
    final usable = media.size.width - side * 2;
    final columns = usable >= 840 ? 4 : (usable >= 560 ? 3 : 2);
    final tileWidth = (usable - gap * (columns - 1)) / columns;
    final textFactor = (media.textScaler.scale(10) / 10).clamp(1.0, 1.8);
    final tileHeight = math.max(tileWidth * 1.32, tileWidth * 0.6 + 112 * textFactor);
    // Wide enough for a landscape photo to still cover the tall card sharply.
    final cacheWidth = (math.max(tileWidth, tileHeight * 1.5) * media.devicePixelRatio).round();

    return Scaffold(
      body: RefreshIndicator(
        color: c.gold,
        edgeOffset: media.padding.top + kToolbarHeight,
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              stretch: true,
              expandedHeight: 230,
              // Collapsed, the bar keeps a white title: it stays dark in light mode too.
              backgroundColor: Theme.of(context).brightness == Brightness.dark ? c.surface : const Color(0xFF1C1810),
              foregroundColor: Colors.white,
              iconTheme: const IconThemeData(color: Colors.white),
              flexibleSpace: _Hero(page: page, board: _board),
            ),
            if (page.groups.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.diamond_outlined,
                  title: t.tr('goldNoPrices'),
                  message: t.tr('goldNoPricesHint'),
                ),
              )
            else ...[
              SliverPersistentHeader(
                pinned: true,
                delegate: _TabsHeader(
                  background: c.ground,
                  border: c.border,
                  child: _GroupTabs(
                    groups: page.groups,
                    selected: _groupId,
                    lang: lang,
                    onSelect: (id) => setState(() => _groupId = id),
                  ),
                ),
              ),
              for (final group in shown) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(side, 18, side, 12),
                  sliver: SliverToBoxAdapter(
                    child: _SectionHeader(group: group, lang: lang),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: side),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: gap,
                      crossAxisSpacing: gap,
                      mainAxisExtent: tileHeight,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _ProductCard(
                        key: ValueKey('goldCard_${group.items[i].id}'),
                        item: group.items[i],
                        group: group,
                        board: _board,
                        lang: lang,
                        cacheWidth: cacheWidth,
                        onTap: () => _showDetail(context, group.items[i], group),
                      ),
                      childCount: group.items.length,
                    ),
                  ),
                ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: 28 + media.padding.bottom)),
            ],
          ],
        ),
      ),
    );
  }

  void _showDetail(BuildContext context, GoldPriceItem item, GoldPriceGroup group) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.hero))),
      builder: (sheetContext) => _ProductSheet(
        item: item,
        group: group,
        board: _board,
        onOpen: (other) {
          Navigator.pop(sheetContext);
          _showDetail(context, other, group);
        },
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.page, required this.board});

  final GoldPricesData page;
  final GoldPriceBoard board;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final url = page.imageUrl;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [c.gold, Color.lerp(c.gold, Colors.black, 0.45)!],
        ),
      ),
      child: Center(child: Icon(Icons.diamond_outlined, size: 72, color: Colors.white.withValues(alpha: 0.35))),
    );
    return FlexibleSpaceBar(
      stretchModes: const [StretchMode.zoomBackground],
      collapseMode: CollapseMode.parallax,
      titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14, end: 16),
      title: Text(
        t.tr('goldPrices'),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18),
      ),
      background: Stack(
        fit: StackFit.expand,
        children: [
          if (url == null)
            fallback
          else
            Image.network(_absolute(url), fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
          // Scrim so the white title reads on any photo.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.35, 1],
                colors: [
                  Colors.black.withValues(alpha: 0.45),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.78),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: 16,
            bottom: 16,
            child: ListenableBuilder(
              listenable: board,
              builder: (context, _) {
                final updatedAt = _later(page.updatedAt, board.heardAt);
                if (updatedAt == null) return const SizedBox.shrink();
                return Container(
                  key: const ValueKey('goldStatus'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (board.anyLive)
                        const _LiveDot(size: 7)
                      else
                        Icon(Icons.schedule_rounded, size: 13, color: Colors.white.withValues(alpha: 0.85)),
                      const SizedBox(width: 5),
                      Text(
                        board.anyLive ? t.tr('goldLivePrices') : _updatedText(t, updatedAt),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the group tabs under the app bar while the grid scrolls.
class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader({required this.child, required this.background, required this.border});

  final Widget child;
  final Color background;
  final Color border;

  static const double _height = 60;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        border: Border(bottom: BorderSide(color: overlapsContent ? border : Colors.transparent)),
      ),
      child: child,
    );
  }

  @override
  bool shouldRebuild(_TabsHeader old) => old.child != child || old.background != background || old.border != border;
}

class _GroupTabs extends StatelessWidget {
  const _GroupTabs({required this.groups, required this.selected, required this.lang, required this.onSelect});

  final List<GoldPriceGroup> groups;
  final String? selected;
  final String lang;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: groups.length + 1,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (_, i) => i == 0
          ? _TabChip(
              key: const ValueKey('goldTab_all'),
              label: t.tr('goldAll'),
              selected: selected == null,
              onTap: () => onSelect(null),
            )
          : _TabChip(
              key: ValueKey('goldTab_${groups[i - 1].id}'),
              label: groups[i - 1].name.of(lang),
              selected: selected == groups[i - 1].id,
              onTap: () => onSelect(groups[i - 1].id),
            ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.gold : c.surface,
        shape: StadiumBorder(side: BorderSide(color: selected ? c.gold : c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? c.onGold : c.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.group, required this.lang});

  final GoldPriceGroup group;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Row(
      children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(color: c.gold, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: group.name.of(lang),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.text),
                ),
                TextSpan(
                  text: '  ${_countText(t, group.items.length)}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.muted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        StatusPill(
          label: t.tr('goldPer', args: {'unit': t.tr('goldUnit${group.unit}')}),
          color: c.goldText,
        ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    super.key,
    required this.item,
    required this.group,
    required this.board,
    required this.lang,
    required this.cacheWidth,
    required this.onTap,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final GoldPriceBoard board;
  final String lang;
  final int cacheWidth;
  final VoidCallback onTap;

  /// Bright gold that reads on the dark fade in both themes.
  static const _priceGold = Color(0xFFF2CF5B);

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Material(
      color: const Color(0xFF0E0F12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The picture fills the whole card; the drawn coin or bar sits high, clear of the text.
          GoldPicture(
            item: item,
            group: group,
            cacheWidth: cacheWidth,
            artAlignment: const Alignment(0, -0.42),
            darkArt: true,
          ),
          // Fade to black under the text so it reads on any photo.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.38, 0.62, 1],
                colors: [Color(0x33000000), Color(0x00000000), Color(0xB3000000), Color(0xF2000000)],
              ),
            ),
          ),
          PositionedDirectional(
            top: 10,
            start: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Text(
                t.tr('goldPer', args: {'unit': t.tr('goldUnit${group.unit}')}),
                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The group says what the item is: "Buy" alone means nothing.
                Text(
                  group.name.of(lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _priceGold.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.name.of(lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.25,
                    shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
                  ),
                ),
                const SizedBox(height: 6),
                _Price(
                  item: item,
                  board: board,
                  size: 18,
                  color: _priceGold,
                  currencyColor: Colors.white.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
          // On top, so the touch ripple shows over the picture.
          Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap),
          ),
        ],
      ),
    );
  }
}

/// A green dot beside a price that is following the market right now.
class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF2ECC71);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: green,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: green.withValues(alpha: 0.55), blurRadius: size * 0.8)],
      ),
    );
  }
}

/// The newest price of an item and its currency, left to right in every language, shrunk to fit.
/// It follows the board on its own, so a new price redraws nothing else.
class _Price extends StatelessWidget {
  const _Price({
    required this.item,
    required this.board,
    required this.size,
    this.color,
    this.currencyColor,
  });

  final GoldPriceItem item;
  final GoldPriceBoard board;
  final double size;
  final Color? color;
  final Color? currencyColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: board,
      builder: (context, _) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            if (board.isLive(item.id)) ...[
              Semantics(
                key: ValueKey('goldLive_${item.id}'),
                label: AppLocalizations.of(context).tr('live'),
                child: _LiveDot(size: math.max(7, size * 0.3)),
              ),
              SizedBox(width: math.max(6, size * 0.28)),
            ],
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: formatGoldPrice(board.priceOf(item)),
                    style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color ?? c.goldText),
                  ),
                  TextSpan(
                    text: ' ${board.currencyOf(item)}',
                    style: TextStyle(
                      fontSize: size * 0.62,
                      fontWeight: FontWeight.w600,
                      color: currencyColor ?? c.muted,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }
}

/// The admin's picture of the item, or a drawn coin or bar when there is none.
class GoldPicture extends StatelessWidget {
  const GoldPicture({
    super.key,
    required this.item,
    required this.group,
    this.cacheWidth,
    this.artAlignment = Alignment.center,
    this.darkArt = false,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final int? cacheWidth;

  /// Where the drawn coin or bar sits when there is no picture.
  final Alignment artAlignment;

  /// Draw it on a dark backdrop in the light theme too (cards put white text over it).
  final bool darkArt;

  @override
  Widget build(BuildContext context) {
    final art = _GoldArt(unit: group.unit, karat: karatOf(group.name.en), alignment: artAlignment, dark: darkArt);
    final url = item.imageUrl;
    if (url == null) return art;
    return Image.network(
      _absolute(url),
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, __, ___) => art,
      frameBuilder: (_, child, frame, sync) => sync
          ? child
          : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 220), child: child),
    );
  }
}

class _GoldArt extends StatelessWidget {
  const _GoldArt({required this.unit, required this.karat, this.alignment = Alignment.center, this.dark = false});

  final String unit;
  final String? karat;
  final Alignment alignment;
  final bool dark;

  static const _light = Color(0xFFF7DF8F);
  static const _deep = Color(0xFF7A5F1A);
  static const _ink = Color(0xCC3B2F0B);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final darkBackdrop = dark || Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      key: const ValueKey('goldArt'),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(alignment.x, alignment.y + 0.1),
          radius: 0.95,
          colors: darkBackdrop
              ? [const Color(0xFF4A3B12), dark ? const Color(0xFF0E0F12) : c.surface]
              : [Color.lerp(c.gold, Colors.white, 0.72)!, Color.lerp(c.gold, Colors.white, 0.9)!],
        ),
      ),
      child: LayoutBuilder(
        builder: (_, box) {
          final size = math.min(box.maxWidth, box.maxHeight);
          final shadow = [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: size * 0.12,
              offset: Offset(0, size * 0.05),
            ),
          ];
          if (unit == 'PIECE') {
            final d = size * 0.46;
            return Align(
              alignment: alignment,
              child: Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_light, c.gold, _deep],
                  ),
                  border: Border.all(color: _light.withValues(alpha: 0.7), width: math.max(2, d * 0.05)),
                  boxShadow: shadow,
                ),
                child: Center(
                  child: Container(
                    width: d * 0.72,
                    height: d * 0.72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: _ink.withValues(alpha: 0.35)),
                    ),
                    child: Icon(Icons.diamond_outlined, size: d * 0.32, color: _ink),
                  ),
                ),
              ),
            );
          }
          final w = math.min(box.maxWidth * 0.58, size * 0.95);
          return Align(
            alignment: alignment,
            child: DecoratedBox(
              decoration: BoxDecoration(boxShadow: shadow, borderRadius: BorderRadius.circular(4)),
              child: ClipPath(
                clipper: _BarClipper(),
                child: Container(
                  width: w,
                  height: w * 0.48,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_light, Color(0xFFD4AF37), _deep],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: karat == null
                      ? null
                      : Text(
                          karat!,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: _ink,
                            fontWeight: FontWeight.w900,
                            fontSize: w * 0.17,
                            letterSpacing: 0.5,
                          ),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A bar seen from the front: the top narrower than the base.
class _BarClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(s.width * 0.14, 0)
    ..lineTo(s.width * 0.86, 0)
    ..lineTo(s.width, s.height)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(_BarClipper old) => false;
}

/// The product page of one price: big picture, the price, and the rest of its group.
class _ProductSheet extends StatelessWidget {
  const _ProductSheet({
    required this.item,
    required this.group,
    required this.board,
    required this.onOpen,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final GoldPriceBoard board;
  final ValueChanged<GoldPriceItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final media = MediaQuery.of(context);
    final others = group.items.where((i) => i.id != item.id).toList();
    final unit = t.tr('goldPer', args: {'unit': t.tr('goldUnit${group.unit}')});
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
      child: SingleChildScrollView(
        // The theme draws the drag handle above this.
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + media.padding.bottom),
        child: Column(
          key: const ValueKey('goldSheet'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.card),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: GoldPicture(
                  item: item,
                  group: group,
                  cacheWidth: (media.size.width * media.devicePixelRatio).round(),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    group.name.of(lang),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.goldText),
                  ),
                ),
                StatusPill(label: unit, color: c.goldText),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              item.name.of(lang),
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.text, height: 1.2),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(
                color: c.goldSoft,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: c.gold.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.tr('goldPrice'),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.muted),
                  ),
                  const SizedBox(height: 4),
                  _Price(item: item, board: board, size: 32),
                  const SizedBox(height: 2),
                  Text(unit, style: TextStyle(fontSize: 12.5, color: c.muted)),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: board,
              builder: (context, _) {
                final live = board.isLive(item.id);
                // A price that stopped being live is as old as the last one that arrived.
                final updatedAt = item.isLive ? _later(item.updatedAt, board.heardAt) : item.updatedAt;
                if (!live && updatedAt == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      if (live)
                        const SizedBox(width: 15, child: Center(child: _LiveDot(size: 8)))
                      else
                        Icon(Icons.schedule_rounded, size: 15, color: c.muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          live ? t.tr('goldLiveNote') : _updatedText(t, updatedAt!),
                          style: TextStyle(fontSize: 12.5, color: c.muted),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (others.isNotEmpty) ...[
              const SizedBox(height: 22),
              Text(
                t.tr('goldMoreIn', args: {'group': group.name.of(lang)}),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text),
              ),
              const SizedBox(height: 10),
              for (final other in others)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: c.raised,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('goldMore_${other.id}'),
                      onTap: () => onOpen(other),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: GoldPicture(
                                  item: other,
                                  group: group,
                                  cacheWidth: (48 * media.devicePixelRatio).round(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                other.name.of(lang),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // The name takes the free space; the price keeps to the end.
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: media.size.width * 0.42),
                              child: _Price(item: other, board: board, size: 15),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
