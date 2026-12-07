import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/di/injection.dart';
import '../../../core/network/api_client.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../l10n/app_localizations.dart';
import 'blog_detail_page.dart';

class BlogPage extends StatefulWidget {
  const BlogPage({super.key});
  @override
  State<BlogPage> createState() => _BlogPageState();
}

class _BlogPageState extends State<BlogPage> {
  final ApiClient _api = sl<ApiClient>();
  bool _loading = true;
  bool _subscribed = false;
  DateTime? _expiresAt;
  double _price = 0;
  double _balance = 0;
  List<dynamic> _posts = [];
  bool _buying = false;
  // Non-null when the last load failed (network / server error). Kept separate
  // from "subscribed but zero posts" so a transient failure shows a retry
  // instead of masquerading as the paywall or an empty "No posts" screen.
  bool _loadFailed = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final status = await _api.dio.get(ApiConstants.subscriptionStatus);
      _subscribed = status.data['active'] == true;
      _expiresAt = status.data['expiresAt'] != null
          ? DateTime.tryParse(status.data['expiresAt'].toString())
          : null;
      _price = double.tryParse((status.data['price'] ?? 0).toString()) ?? 0;
      // Load balance for the subscribe-confirmation modal — non-fatal if it fails.
      try {
        final bal = await _api.dio.get(ApiConstants.balance);
        _balance = double.tryParse((bal.data['amount'] ?? 0).toString()) ?? 0;
      } catch (_) {}

      if (_subscribed) {
        try {
          final posts = await _api.dio.get(ApiConstants.blog);
          final data = posts.data;
          _posts = data is List ? data : <dynamic>[];
        } on DioException catch (e) {
          if (e.response?.statusCode == 403) {
            // Backend reports no active subscription after all → show paywall.
            _subscribed = false;
            _posts = [];
          } else {
            // Real failure (timeout / 5xx / offline). Don't hide it as "no posts".
            rethrow;
          }
        }
      } else {
        _posts = [];
      }
    } catch (_) {
      // The status call (or a genuine posts failure) blew up — surface a retry
      // rather than silently dropping the user onto the paywall.
      _loadFailed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Confirmation modal before subscribing
  Future<bool> _showSubscribeModal() async {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    final newBalance = _balance - _price;
    final notEnough = _balance < _price;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            16 + MediaQuery.of(ctx).viewPadding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.goldSoft, borderRadius: BorderRadius.circular(AppRadius.control)),
                child: Icon(Icons.article_outlined, size: 28, color: c.goldText),
              ),
              const SizedBox(height: 12),
              Text(
                t.tr('subscribeConfirm'),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: c.text),
              ),
              const SizedBox(height: 6),
              Text(
                t.tr('subscribeIntro'),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 14, height: 1.45),
              ),
              const SizedBox(height: 18),
              _row(t.tr('balance'), '\$${_balance.toStringAsFixed(2)}'),
              _row(
                '${t.tr('subscribeFor')} (${t.tr('monthly')})',
                '-\$${_price.toStringAsFixed(2)}',
                valueColor: c.sell,
              ),
              Divider(height: 24, color: c.border),
              _row(
                t.tr('newBalance'),
                '\$${newBalance.toStringAsFixed(2)}',
                valueColor: c.goldText,
                bold: true,
              ),
              if (notEnough) ...[
                const SizedBox(height: 12),
                InlineNote(text: t.tr('insufficientBalance'), error: true, icon: Icons.warning_amber),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(t.tr('cancel')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: notEnough
                          ? null
                          : () => Navigator.pop(ctx, true),
                      child: Text(
                        '${t.tr('confirm')} • \$${_price.toStringAsFixed(2)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    return confirmed == true;
  }

  Widget _row(
    String label,
    String value, {
    Color? valueColor,
    bool bold = false,
  }) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: c.muted, fontSize: 14),
            ),
          ),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              fontSize: bold ? 18 : 14,
              color: valueColor ?? c.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _subscribe() async {
    final confirmed = await _showSubscribeModal();
    if (!confirmed) return;
    setState(() => _buying = true);
    try {
      await _api.dio.post(ApiConstants.subscriptionBuy);
      await _load();
    } catch (e) {
      if (!mounted) return;
      String msg = 'Failed';
      try {
        msg = (e as dynamic).response?.data?['message']?.toString() ?? 'Failed';
      } catch (_) {}
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  String _remaining() {
    if (_expiresAt == null) return '—';
    final ms = _expiresAt!.difference(DateTime.now()).inMinutes;
    if (ms <= 0) return 'expired';
    final d = ms ~/ (60 * 24);
    final h = (ms % (60 * 24)) ~/ 60;
    if (d > 0) return '${d}d ${h}h';
    return '${h}h';
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: t.tr('blogTitle')),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _loadFailed
                          ? _buildError(t)
                          : !_subscribed
                          ? _buildSubscribeWall(t)
                          : _buildPostsList(t),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(AppLocalizations t) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
      children: [
        EmptyState(
          icon: Icons.cloud_off,
          title: t.tr('postsLoadError'),
          action: OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: Text(t.tr('retry')),
          ),
        ),
      ],
    );
  }

  Widget _buildSubscribeWall(AppLocalizations t) {
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        AppCard(
          radius: AppRadius.hero,
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
          child: Column(
            children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.goldSoft, borderRadius: BorderRadius.circular(22)),
                child: Icon(Icons.article_outlined, size: 36, color: c.goldText),
              ),
              const SizedBox(height: 16),
              Text(
                t.tr('subscribeRequired'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.text),
              ),
              const SizedBox(height: 20),
              if (_price > 0) ...[
                Text(
                  '${t.tr('subscribePrice')} \$${_price.toStringAsFixed(2)} / ${t.tr('perMonth')}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.goldText,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: t.tr('subscribeButton'),
                  busy: _buying,
                  onPressed: _subscribe,
                ),
              ] else
                Text(
                  t.tr('noCardsAvailable'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPostsList(AppLocalizations t) {
    final c = context.colors;
    if (_posts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SubscriptionBanner(remaining: _remaining()),
          const SizedBox(height: 24),
          EmptyState(icon: Icons.article_outlined, title: t.tr('noPosts')),
        ],
      );
    }

    final featured = _posts.first as Map<String, dynamic>;
    final rest = _posts.sublist(1).cast<Map<String, dynamic>>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _SubscriptionBanner(remaining: _remaining()),
        const SizedBox(height: 16),
        // Featured (large) card
        _FeaturedPostCard(post: featured),
        if (rest.isNotEmpty) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: c.gold,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                AppLocalizations.of(context).tr('morePosts'),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.text),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...rest.map((p) => _CompactPostCard(post: p)),
        ],
      ],
    );
  }
}

// ─── Blog card components ──────────────────────────────────────

String _resolveImageUrl(String url) {
  if (url.isEmpty || url.startsWith('http')) return url;
  return '${ApiConstants.host}$url';
}

String _excerpt(String html, int maxChars) {
  // Strip tags + collapse whitespace for the preview snippet
  final stripped = html
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (stripped.length <= maxChars) return stripped;
  return '${stripped.substring(0, maxChars).trimRight()}…';
}

String _shortDate(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[d.month - 1]} ${d.day}';
}

void _openDetail(BuildContext context, Map<String, dynamic> post) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => BlogDetailPage(post: post)),
  );
}

/// Placeholder shown when a post image is missing or fails to load.
class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({this.icon = Icons.image_outlined, this.size = 32, this.gold = false});

  final IconData icon;
  final double size;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      color: gold ? c.goldSoft : c.raised,
      alignment: Alignment.center,
      child: Icon(icon, color: gold ? c.goldText : c.muted, size: size),
    );
  }
}

class _SubscriptionBanner extends StatelessWidget {
  final String remaining;
  const _SubscriptionBanner({required this.remaining});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.goldSoft,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Row(
        children: [
          Icon(Icons.verified, color: c.goldText, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t.tr('subscriptionActive'),
              style: TextStyle(
                color: c.goldText,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          Icon(Icons.access_time, size: 13, color: c.muted),
          const SizedBox(width: 4),
          Text(
            '${t.tr('subscriptionExpires')} $remaining',
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Big hero-style card for the most-recent post. Tap → detail page.
class _FeaturedPostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  const _FeaturedPostCard({required this.post});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final imageUrl = _resolveImageUrl(post['imageUrl']?.toString() ?? '');
    final title = post['title']?.toString() ?? '';
    final excerpt = _excerpt(post['content']?.toString() ?? '', 130);
    final published = DateTime.tryParse(post['publishedAt']?.toString() ?? '');

    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => _openDetail(context, post),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (imageUrl.isNotEmpty)
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const _ImagePlaceholder(size: 40),
                  ),
                ),
                PositionedDirectional(
                  top: 12,
                  start: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.gold,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.star, size: 12, color: c.onGold),
                        const SizedBox(width: 4),
                        Text(
                          AppLocalizations.of(context).tr('featured'),
                          style: TextStyle(
                            color: c.onGold,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (published != null) ...[
                  Row(
                    children: [
                      Icon(
                        Icons.calendar_today,
                        size: 12,
                        color: c.goldText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _shortDate(published),
                        style: TextStyle(
                          color: c.goldText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: c.text,
                  ),
                ),
                if (excerpt.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    excerpt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: c.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      AppLocalizations.of(context).tr('readArticle'),
                      style: TextStyle(
                        color: c.goldText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward,
                      size: 14,
                      color: c.goldText,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact horizontal card: thumbnail + title + date on the right.
class _CompactPostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  const _CompactPostCard({required this.post});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final imageUrl = _resolveImageUrl(post['imageUrl']?.toString() ?? '');
    final title = post['title']?.toString() ?? '';
    final excerpt = _excerpt(post['content']?.toString() ?? '', 75);
    final published = DateTime.tryParse(post['publishedAt']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: EdgeInsets.zero,
        radius: AppRadius.control,
        onTap: () => _openDetail(context, post),
        // Fixed card height keeps every compact card uniform and lets the
        // thumbnail (BoxFit.cover) crop tall/portrait posters instead of
        // stretching the row to the image's natural aspect ratio. The fixed
        // height also bounds CrossAxisAlignment.stretch, which would
        // otherwise force an infinite height inside the ListView.
        child: SizedBox(
          height: 104,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Thumbnail
              SizedBox(
                width: 110,
                child: imageUrl.isEmpty
                    ? const _ImagePlaceholder(icon: Icons.article_outlined, size: 28, gold: true)
                    : Image.network(
                        imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const _ImagePlaceholder(size: 24),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              height: 1.25,
                              color: c.text,
                            ),
                          ),
                          if (excerpt.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              excerpt,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.muted,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (published != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today,
                                size: 11,
                                color: c.goldText,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _shortDate(published),
                                style: TextStyle(
                                  color: c.goldText,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.arrow_forward_ios,
                                size: 11,
                                color: c.muted,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
