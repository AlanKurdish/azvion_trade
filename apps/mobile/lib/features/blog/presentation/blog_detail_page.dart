import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';

class BlogDetailPage extends StatelessWidget {
  final Map<String, dynamic> post;
  const BlogDetailPage({super.key, required this.post});

  String _resolveImageUrl(String url) {
    if (url.isEmpty || url.startsWith('http')) return url;
    return '${ApiConstants.host}$url';
  }

  String _formatDate(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final raw = post['imageUrl']?.toString() ?? '';
    final imageUrl = _resolveImageUrl(raw);
    final hasImage = imageUrl.isNotEmpty;
    final title = post['title']?.toString() ?? '';
    final content = post['content']?.toString() ?? '';
    final published = DateTime.tryParse(post['publishedAt']?.toString() ?? '');

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // Collapsing hero image with title
          SliverAppBar(
            expandedHeight: hasImage ? 280 : 100,
            pinned: true,
            stretch: true,
            backgroundColor: c.ground,
            surfaceTintColor: Colors.transparent,
            // Over a photo the back button sits on a dark scrim so it stays
            // readable on any image and on the collapsed bar in both themes.
            leading: hasImage ? const _ScrimBackButton() : null,
            iconTheme: IconThemeData(color: c.text),
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [StretchMode.zoomBackground, StretchMode.fadeTitle],
              background: hasImage
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: c.raised,
                            alignment: Alignment.center,
                            child: Icon(Icons.image_outlined, color: c.muted, size: 60),
                          ),
                        ),
                        // Photo scrim: darkens the top and bottom edges of the image.
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black54,
                                Colors.transparent,
                                Colors.transparent,
                                Colors.black87,
                              ],
                              stops: [0, 0.25, 0.55, 1],
                            ),
                          ),
                        ),
                      ],
                    )
                  : Container(color: c.goldSoft),
            ),
          ),

          // Title block
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (published != null)
                    Row(
                      children: [
                        Icon(Icons.calendar_today, size: 13, color: c.goldText),
                        const SizedBox(width: 6),
                        Text(
                          _formatDate(published),
                          style: TextStyle(color: c.goldText, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Gold underline accent
                  Container(
                    width: 50,
                    height: 3,
                    margin: const EdgeInsets.only(top: 14),
                    decoration: BoxDecoration(
                      color: c.gold,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Content
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
              child: HtmlWidget(
                content,
                textStyle: TextStyle(
                  fontSize: 16,
                  height: 1.65,
                  color: c.text.withValues(alpha: 0.9),
                ),
                baseUrl: Uri.parse(ApiConstants.host),
                onTapUrl: (url) async {
                  final uri = Uri.tryParse(url);
                  if (uri == null) return false;
                  return launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Back button on a round dark scrim, for use over photos.
class _ScrimBackButton extends StatelessWidget {
  const _ScrimBackButton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          padding: EdgeInsets.zero,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const BackButtonIcon(),
          color: Colors.white,
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
    );
  }
}
