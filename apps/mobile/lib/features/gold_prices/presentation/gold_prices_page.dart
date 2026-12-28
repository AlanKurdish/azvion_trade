import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/currency/currency_prefs.dart';
import '../../../core/currency/currency_switch.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_errors.dart';
import '../../../core/network/websocket_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/price_format.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../data/gold_price_board.dart';
import '../data/gold_prices_datasource.dart';
import '../data/product_prefs.dart';
import '../data/slides_datasource.dart';
import 'slideshow.dart';

/// "21K" from a group name such as "Gold 21K", stamped on the drawn bar when a price has no picture.
String? karatOf(String name) {
  final m =
      RegExp(r'(\d{1,2})\s*(?:k|kt|karat)(?![a-z])', caseSensitive: false).firstMatch(name) ??
      RegExp(r'(?:^|\D)(24|22|21|18|14)(?!\d)').firstMatch(name);
  return m == null ? null : '${m.group(1)}K';
}

/// "1 product", "2 products"; Arabic has its own words for one, two and eleven or more.
String _countText(AppLocalizations t, int n) => switch (n) {
  1 => t.tr('goldItemsCountOne'),
  2 => t.tr('goldItemsCountTwo'),
  >= 11 => t.tr('goldItemsCountMany', args: {'n': '$n'}),
  _ => t.tr('goldItemsCount', args: {'n': '$n'}),
};

String _updatedText(AppLocalizations t, DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return t.tr('goldUpdatedNow');
  if (d.inHours < 1) return t.tr('goldUpdatedMinutes', args: {'n': '${d.inMinutes}'});
  if (d.inDays < 1) return t.tr('goldUpdatedHours', args: {'n': '${d.inHours}'});
  String two(int n) => n.toString().padLeft(2, '0');
  return t.tr('goldUpdatedOn', args: {'date': '${at.year}-${two(at.month)}-${two(at.day)}'});
}

DateTime? _later(DateTime? a, DateTime? b) => a == null || (b != null && b.isAfter(a)) ? b : a;

/// A product and the group it is in.
typedef _Product = (GoldPriceGroup, GoldPriceItem);

/// The landing page: the slideshow on top, then every product with its price in a grid.
class GoldPricesPage extends StatefulWidget {
  const GoldPricesPage({super.key, this.datasource, this.slides, this.prefs, this.currency, this.events});

  final GoldPricesDatasource? datasource;
  final SlidesDatasource? slides;
  final ProductPrefs? prefs;
  final CurrencyPrefs? currency;

  /// The server's events by name; the app's own connection when left out.
  final Stream<dynamic> Function(String event)? events;

  @override
  State<GoldPricesPage> createState() => _GoldPricesPageState();
}

class _GoldPricesPageState extends State<GoldPricesPage> with WidgetsBindingObserver {
  late final GoldPricesDatasource _data = widget.datasource ?? sl<GoldPricesDatasource>();
  late final SlidesDatasource _slidesData = widget.slides ?? sl<SlidesDatasource>();
  late final ProductPrefs _prefs = widget.prefs ?? sl<ProductPrefs>();
  late final CurrencyPrefs _currency = widget.currency ?? sl<CurrencyPrefs>();
  late final _board = GoldPriceBoard(currency: _currency);
  final _subs = <StreamSubscription<dynamic>>[];
  GoldPricesData? _page;
  Object? _error;
  bool _loading = true;

  /// Null until the first answer, whose place is kept free.
  List<Slide>? _slides;

  /// Pictures of the top that the server does not have. They are tried again, unseen, at every refresh.
  final _missing = <String>{};
  int _online = 0;

  /// The selected group tab; null shows every group.
  String? _groupId;
  bool _onlyFavorites = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs.addListener(_prefsChanged);
    _loadAll();
    final events = widget.events ?? sl<WebSocketClient>().on;
    _subs.add(events('gold:updated').listen((_) => _load()));
    _subs.add(events('gold:prices').listen(_board.receive));
    // Changes made while the connection was down were not heard.
    _subs.add(events('connected').listen((_) => _loadAll()));
    _subs.add(events('online:count').listen((data) {
      final count = data is Map ? data['count'] : null;
      if (count is num) setState(() => _online = count.toInt());
    }));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Changes made while the app was in the background were not heard.
    if (state == AppLifecycleState.resumed) _loadAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _prefs.removeListener(_prefsChanged);
    for (final sub in _subs) {
      sub.cancel();
    }
    _board.dispose();
    super.dispose();
  }

  void _prefsChanged() => setState(() {});

  Future<void> _loadAll() => Future.wait([_load(), _loadSlides()]);

  Future<void> _load() async {
    try {
      final page = await _data.load();
      if (!mounted) return;
      _board.load(page);
      _currency.heard(page.usdToIqd);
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

  void _pictureMissing(String url) {
    if (mounted && _missing.add(url)) setState(() {});
  }

  void _retryMissing() {
    for (final url in _missing.toList()) {
      var failed = false;
      precacheImage(NetworkImage(ApiConstants.absoluteUrl(url)), context, onError: (_, __) => failed = true).then((_) {
        if (mounted && !failed) setState(() => _missing.remove(url));
      });
    }
  }

  Future<void> _loadSlides() async {
    List<Slide>? slides;
    try {
      slides = await _slidesData.load();
    } catch (e) {
      debugPrint('The slideshow could not be loaded: $e'); // the products matter more
    }
    if (!mounted) return;
    setState(() => _slides = slides ?? _slides ?? const []);
    _retryMissing();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: context.colors.gold,
          onRefresh: _loadAll,
          child: LayoutBuilder(
            builder: (context, box) => CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [_slideshow(context, box), ..._products(context, box.maxWidth)],
            ),
          ),
        ),
      ),
    );
  }

  /// The slides that have their picture, else the page picture; null while they are on their way.
  List<Slide>? get _top {
    final slides = _slides?.where((s) => !_missing.contains(s.imageUrl)).toList();
    final picture = _page?.imageUrl;
    if (slides == null || slides.isNotEmpty || picture == null || _missing.contains(picture)) return slides;
    return [Slide(imageUrl: picture)];
  }

  /// As wide as a banner is usually made (16:9); no gap when there is nothing to show.
  Widget _slideshow(BuildContext context, BoxConstraints box) {
    final c = context.colors;
    final height = math.min(((box.maxWidth - 24) * 9 / 16).clamp(150.0, 340.0), math.max(150.0, box.maxHeight * 0.5));
    final slides = _top;
    if (slides != null && slides.isEmpty) return const SliverToBoxAdapter(child: SizedBox(height: 4));
    return SliverPadding(
      padding: const EdgeInsets.only(top: 10),
      sliver: SliverToBoxAdapter(
        child: slides == null
            ? Container(
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(AppRadius.hero)),
              )
            : HomeSlideshow(
                key: ValueKey(slides.map((s) => s.imageUrl).join(' ')),
                slides: slides,
                height: height,
                onMissing: _pictureMissing,
              ),
      ),
    );
  }

  List<Widget> _products(BuildContext context, double width) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final page = _page;
    if (page == null || page.groups.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : page == null
              ? EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: t.tr('goldLoadFailed'),
                  message: _error == null ? null : apiErrorText(t, _error!),
                  action: OutlinedButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      _loadAll();
                    },
                    child: Text(t.tr('retry')),
                  ),
                )
              : EmptyState(
                  icon: Icons.diamond_outlined,
                  title: t.tr('goldNoPrices'),
                  message: t.tr('goldNoPricesHint'),
                ),
        ),
      ];
    }

    final lang = Localizations.localeOf(context).languageCode;
    final media = MediaQuery.of(context);
    // Groups of the same name are one to the reader. With a single name there is nothing to choose.
    final names = <String, String>{}; // name: the first group that has it
    for (final group in page.groups) {
      names.putIfAbsent(group.name.of(lang), () => group.id);
    }
    if (names.length == 1) names.clear();
    String? selected;
    for (final group in page.groups) {
      if (group.id == _groupId && names.isNotEmpty) selected = group.name.of(lang);
    }
    final shown = <_Product>[
      for (final group in page.groups)
        for (final item in group.items)
          if (_onlyFavorites ? _prefs.isFavorite(item.id) : selected == null || group.name.of(lang) == selected)
            (group, item),
    ];

    // The chosen two or three columns on phones, more on wider screens.
    final dense = _prefs.columns == 3;
    final side = dense ? 12.0 : 16.0, gap = dense ? 8.0 : 12.0;
    final usable = width - side * 2;
    final columns = _prefs.columns + (usable >= 840 ? (dense ? 3 : 2) : (usable >= 560 ? 1 : 0));
    final tileWidth = (usable - gap * (columns - 1)) / columns;
    // Wide enough for a landscape photo to cover the tall picture sharply.
    final cacheWidth = (tileWidth * 2 * media.devicePixelRatio).round();

    return [
      SliverToBoxAdapter(
        child: _GridHeader(page: page, board: _board, count: shown.length, online: _online, prefs: _prefs),
      ),
      SliverPersistentHeader(
        pinned: true,
        delegate: _TabsHeader(
          background: c.ground,
          border: c.border,
          child: _GroupTabs(
            names: names,
            selected: selected,
            onlyFavorites: _onlyFavorites,
            onSelect: (id) => setState(() {
              _groupId = id;
              _onlyFavorites = false;
            }),
            onFavorites: () => setState(() => _onlyFavorites = true),
          ),
        ),
      ),
      if (shown.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.favorite_border_rounded,
            title: t.tr('noFavorites'),
            message: t.tr('noFavoritesHint'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 0),
          sliver: SliverList.builder(
            itemCount: (shown.length / columns).ceil(),
            itemBuilder: (context, row) {
              final products = shown.skip(row * columns).take(columns).toList();
              return Padding(
                padding: EdgeInsets.only(bottom: gap),
                // The cards of a row are as tall as the one with the most text.
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, product) in products.indexed) ...[
                        if (i > 0) SizedBox(width: gap),
                        SizedBox(
                          width: tileWidth,
                          child: _ProductCard(
                            key: ValueKey('goldCard_${product.$2.id}'),
                            item: product.$2,
                            group: product.$1,
                            board: _board,
                            prefs: _prefs,
                            lang: lang,
                            // "We buy" alone says nothing beside the products of other groups.
                            showGroup: selected == null || _onlyFavorites,
                            dense: dense,
                            cacheWidth: cacheWidth,
                            onTap: () => _showDetail(context, product),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      SliverToBoxAdapter(child: SizedBox(height: 28 + media.padding.bottom)),
    ];
  }

  void _showDetail(BuildContext context, _Product product) {
    final (group, item) = product;
    final lang = Localizations.localeOf(context).languageCode;
    final others = <_Product>[
      for (final g in _page?.groups ?? const <GoldPriceGroup>[])
        if (g.name.of(lang) == group.name.of(lang))
          for (final i in g.items)
            if (i.id != item.id) (g, i),
    ];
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
        prefs: _prefs,
        others: others,
        onOpen: (other) {
          Navigator.pop(sheetContext);
          _showDetail(context, other);
        },
      ),
    );
  }
}

/// The title of the products: how many there are, how fresh the prices are, how many people
/// are online, and the choice of two or three columns.
class _GridHeader extends StatelessWidget {
  const _GridHeader({
    required this.page,
    required this.board,
    required this.count,
    required this.online,
    required this.prefs,
  });

  final GoldPricesData page;
  final GoldPriceBoard board;
  final int count;
  final int online;
  final ProductPrefs prefs;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final style = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.muted);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 18, 16, 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    t.tr('products'),
                    maxLines: 1,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.text, height: 1.25),
                  ),
                ),
                const SizedBox(height: 3),
                ListenableBuilder(
                  listenable: board,
                  builder: (context, _) {
                    final updatedAt = _later(page.updatedAt, board.heardAt);
                    return Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        if (updatedAt != null)
                          Row(
                            key: const ValueKey('goldStatus'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (board.anyLive)
                                const _LiveDot(size: 7)
                              else
                                Icon(Icons.schedule_rounded, size: 14, color: c.muted),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  board.anyLive ? t.tr('goldLivePrices') : _updatedText(t, updatedAt),
                                  style: style,
                                ),
                              ),
                            ],
                          ),
                        if (count > 0) Text(_countText(t, count), style: style),
                        // Not when it is only the reader.
                        if (online > 1) Text('$online ${t.tr('online')}', style: style),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          CurrencySwitch(
            prefs: board.currency,
            marked: () => board.shown,
            margin: const EdgeInsetsDirectional.only(end: 8),
          ),
          _ColumnsSwitch(prefs: prefs),
        ],
      ),
    );
  }
}

/// Two joined buttons: three or two products in a row.
class _ColumnsSwitch extends StatelessWidget {
  const _ColumnsSwitch({required this.prefs});

  final ProductPrefs prefs;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        side: BorderSide(color: c.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (columns, icon, label) in const [
              (3, Icons.grid_on_rounded, 'threeColumns'),
              (2, Icons.grid_view_rounded, 'twoColumns'),
            ])
              IconButton(
                key: ValueKey('columns_$columns'),
                tooltip: t.tr(label),
                isSelected: prefs.columns == columns,
                onPressed: () => prefs.setColumns(columns),
                constraints: const BoxConstraints.tightFor(width: 44, height: 40),
                padding: EdgeInsets.zero,
                style: ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: WidgetStatePropertyAll(prefs.columns == columns ? c.goldSoft : Colors.transparent),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.tile - 3)),
                  ),
                ),
                icon: Icon(icon, size: 20, color: prefs.columns == columns ? c.goldText : c.muted),
              ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the group tabs at the top while the grid scrolls.
class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader({required this.child, required this.background, required this.border});

  final Widget child;
  final Color background;
  final Color border;

  static const double _height = 58;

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
  const _GroupTabs({
    required this.names,
    required this.selected,
    required this.onlyFavorites,
    required this.onSelect,
    required this.onFavorites,
  });

  /// Each group name once, with the id that selects it.
  final Map<String, String> names;
  final String? selected;
  final bool onlyFavorites;
  final ValueChanged<String?> onSelect;
  final VoidCallback onFavorites;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TabChip(
            key: const ValueKey('goldTab_all'),
            label: t.tr('goldAll'),
            selected: selected == null && !onlyFavorites,
            onTap: () => onSelect(null),
          ),
          _TabChip(
            key: const ValueKey('goldTab_favorites'),
            icon: Icons.favorite_rounded,
            label: t.tr('favorites'),
            selected: onlyFavorites,
            onTap: onFavorites,
          ),
          for (final MapEntry(key: name, value: id) in names.entries)
            _TabChip(
              key: ValueKey('goldTab_$id'),
              label: name,
              selected: selected == name && !onlyFavorites,
              onTap: () => onSelect(id),
            ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.onGold : c.text;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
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
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: selected ? c.onGold : c.goldText),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The picture on top, melting into the card, with the texts under it: nothing covers the product.
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    super.key,
    required this.item,
    required this.group,
    required this.board,
    required this.prefs,
    required this.lang,
    required this.showGroup,
    required this.dense,
    required this.cacheWidth,
    required this.onTap,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final GoldPriceBoard board;
  final ProductPrefs prefs;
  final String lang;
  final bool showGroup;

  /// Three in a row: smaller texts.
  final bool dense;
  final int cacheWidth;
  final VoidCallback onTap;

  /// Width to height: a little taller than wide, as jewellery is photographed.
  static const _pictureShape = 1 / 1.18;

  /// Dark in both themes, which gold looks best on, with a bright gold for the price.
  static const _dark = Color(0xFF12151D);
  static const _priceGold = Color(0xFFF2CF5B);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inset = dense ? 9.0 : 13.0;
    final note = item.note.of(lang);
    return Material(
      color: _dark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dense ? AppRadius.tile : AppRadius.card),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: _pictureShape,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // One pixel short, so its soft edge never shows under the dark that covers it.
                    Positioned.fill(
                      bottom: 1,
                      child: GoldPicture(item: item, group: group, cacheWidth: cacheWidth, darkArt: true),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.68, 1],
                          colors: [Color(0x0012151D), _dark],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(inset, 2, inset, dense ? 9 : 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showGroup)
                      Text(
                        group.name.of(lang),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 10 : 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                    Text(
                      item.name.of(lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: dense ? 12.5 : 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: dense ? 4 : 6),
                    _Price(
                      item: item,
                      board: board,
                      size: dense ? 14.5 : 18,
                      color: _priceGold,
                      currencyColor: Colors.white.withValues(alpha: 0.7),
                      currencyBelow: dense,
                    ),
                    if (note != null) ...[
                      SizedBox(height: dense ? 4 : 6),
                      Text(
                        note,
                        key: ValueKey('note_${item.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 10 : 12,
                          color: Colors.white.withValues(alpha: 0.72),
                          height: 1.25,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          // Over the picture and the texts, so the touch ripple shows on all of the card.
          Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap),
          ),
          // Last, so a touch on it does not open the product.
          PositionedDirectional(
            top: 0,
            end: 0,
            child: _FavoriteButton(key: ValueKey('favorite_${item.id}'), id: item.id, prefs: prefs),
          ),
        ],
      ),
    );
  }
}

/// The heart of a product: filled while it is a favorite.
class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({super.key, required this.id, required this.prefs, this.overPicture = true});

  final String id;
  final ProductPrefs prefs;

  /// White on a dark disc, for the top of a card; otherwise in the colours of the page.
  final bool overPicture;

  static const _red = Color(0xFFFF5A5F);

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final favorite = prefs.isFavorite(id);
        return IconButton(
          tooltip: t.tr(favorite ? 'removeFavorite' : 'addFavorite'),
          isSelected: favorite,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          onPressed: () => prefs.toggleFavorite(id),
          icon: Container(
            width: overPicture ? 28 : 40,
            height: overPicture ? 28 : 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: overPicture ? Colors.black.withValues(alpha: 0.45) : c.raised,
            ),
            child: Icon(
              favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: overPicture ? 16 : 21,
              color: favorite ? _red : (overPicture ? Colors.white : c.muted),
            ),
          ),
        );
      },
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
    this.currencyBelow = false,
  });

  final GoldPriceItem item;
  final GoldPriceBoard board;
  final double size;
  final Color? color;
  final Color? currencyColor;

  /// The currency on a line of its own, which leaves a narrow card's width to the figure.
  final bool currencyBelow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final figure = TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color ?? c.goldText);
        final currency = TextStyle(
          fontSize: math.max(10, size * 0.62),
          fontWeight: FontWeight.w600,
          color: currencyColor ?? c.muted,
        );
        final (price, unit) = board.priceOf(item);
        final line = FittedBox(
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
                  child: _LiveDot(size: math.max(6, size * 0.3)),
                ),
                SizedBox(width: math.max(5, size * 0.28)),
              ],
              Text.rich(
                TextSpan(
                  text: formatPrice(price),
                  style: figure,
                  children: [if (!currencyBelow) TextSpan(text: ' $unit', style: currency)],
                ),
                maxLines: 1,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        );
        if (!currencyBelow) return line;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line,
            Text(unit, maxLines: 1, textDirection: TextDirection.ltr, style: currency),
          ],
        );
      },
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
    this.darkArt = false,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final int? cacheWidth;

  /// Draw it on a dark backdrop in the light theme too (cards put white text over it).
  final bool darkArt;

  @override
  Widget build(BuildContext context) {
    final art = _GoldArt(unit: group.unit, karat: karatOf(group.name.en), dark: darkArt);
    final url = item.imageUrl;
    if (url == null) return art;
    return Image.network(
      ApiConstants.absoluteUrl(url),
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
  const _GoldArt({required this.unit, required this.karat, this.dark = false});

  final String unit;
  final String? karat;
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
          center: const Alignment(0, 0.1),
          radius: 0.95,
          colors: darkBackdrop
              ? [const Color(0xFF4A3B12), dark ? _ProductCard._dark : c.surface]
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
            return Center(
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
          return Center(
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
    required this.prefs,
    required this.others,
    required this.onOpen,
  });

  final GoldPriceItem item;
  final GoldPriceGroup group;
  final GoldPriceBoard board;
  final ProductPrefs prefs;

  /// The rest of its group.
  final List<_Product> others;
  final ValueChanged<_Product> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final media = MediaQuery.of(context);
    final note = item.note.of(lang);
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
              // Jewellery is mostly photographed upright: square, but never more than half the screen.
              child: SizedBox(
                height: math.min(media.size.width - 40, media.size.height * 0.46),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name.of(lang),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.goldText),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.name.of(lang),
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.text, height: 1.2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _FavoriteButton(key: const ValueKey('sheetFavorite'), id: item.id, prefs: prefs, overPicture: false),
              ],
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
                  if (note != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      note,
                      key: ValueKey('note_${item.id}'),
                      style: TextStyle(fontSize: 14, color: c.text, height: 1.45),
                    ),
                  ],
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
                t.tr('moreProducts'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text),
              ),
              const SizedBox(height: 10),
              for (final (otherGroup, other) in others)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: c.raised,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('goldMore_${other.id}'),
                      onTap: () => onOpen((otherGroup, other)),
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
                                  group: otherGroup,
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
