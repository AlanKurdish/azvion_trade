import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../data/slides_datasource.dart';

/// The admin's slides, moving on by themselves every few seconds.
/// Give it a key made from the slides, so other slides start from the first one.
class HomeSlideshow extends StatefulWidget {
  const HomeSlideshow({
    super.key,
    required this.slides,
    required this.height,
    this.every = const Duration(seconds: 4),
    this.onMissing,
  });

  final List<Slide> slides;
  final double height;
  final Duration every;

  /// Told the address of a picture that could not be loaded.
  final ValueChanged<String>? onMissing;

  @override
  State<HomeSlideshow> createState() => _HomeSlideshowState();
}

class _HomeSlideshowState extends State<HomeSlideshow> {
  final _pages = PageController();
  Timer? _timer;
  int _current = 0;

  /// Not while another tab is shown, nor when the phone is set to reduce motion.
  bool _moves = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = Visibility.of(context) && !MediaQuery.disableAnimationsOf(context);
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// The one clock: a swipe starts it over, so the slide just opened stays its full time.
  void _schedule() {
    _timer?.cancel();
    if (!_moves || widget.slides.length < 2) return;
    _timer = Timer(widget.every, () {
      _schedule();
      if (!_pages.hasClients) return;
      _pages.animateToPage(
        (_current + 1) % widget.slides.length,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _open(String link) async {
    final uri = Uri.tryParse(link.contains(':') ? link : 'https://$link');
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('The link of a slide could not be opened: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final slides = widget.slides;
    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: slides.length,
            onPageChanged: (i) {
              setState(() => _current = i);
              _schedule();
            },
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _SlideCard(
                slide: slides[i],
                onOpen: slides[i].link == null ? null : () => _open(slides[i].link!),
                onMissing: widget.onMissing,
              ),
            ),
          ),
          if (slides.length > 1)
            PositionedDirectional(
              end: 24,
              bottom: 12,
              child: IgnorePointer(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < slides.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: i == _current ? 18 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: i == _current ? c.gold : Colors.white.withValues(alpha: 0.75),
                          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3)],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({required this.slide, this.onOpen, this.onMissing});

  final Slide slide;
  final VoidCallback? onOpen;
  final ValueChanged<String>? onMissing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = slide.title;
    final description = slide.description;
    return Material(
      color: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.hero),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            ApiConstants.absoluteUrl(slide.imageUrl),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) {
              // After this frame: the page takes the slide away.
              WidgetsBinding.instance.addPostFrameCallback((_) => onMissing?.call(slide.imageUrl));
              return const SizedBox.shrink();
            },
            frameBuilder: (_, child, frame, sync) => sync
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 260),
                    child: child,
                  ),
          ),
          if (title != null || description != null)
            Align(
              alignment: Alignment.bottomCenter,
              // Dark fade over the photo, with white text, in both themes.
              child: Container(
                width: double.infinity,
                padding: const EdgeInsetsDirectional.fromSTEB(14, 28, 72, 12),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xCC000000), Color(0x00000000)],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    if (description != null)
                      Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5),
                      ),
                  ],
                ),
              ),
            ),
          if (onOpen != null) Material(type: MaterialType.transparency, child: InkWell(onTap: onOpen)),
        ],
      ),
    );
  }
}
