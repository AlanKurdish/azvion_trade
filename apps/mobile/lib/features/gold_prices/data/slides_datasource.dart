import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';

String? _text(Object? v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

/// One picture of the slideshow, with an optional text and link.
class Slide {
  const Slide({required this.imageUrl, this.title, this.description, this.link});

  /// As the server gives it, usually /uploads/slideshow/...
  final String imageUrl;
  final String? title;
  final String? description;
  final String? link;

  factory Slide.fromJson(Map<String, dynamic> j) => Slide(
        imageUrl: '${j['imageUrl'] ?? ''}',
        title: _text(j['title']),
        description: _text(j['description']),
        link: _text(j['link']),
      );
}

/// The slideshow the admin fills in (public, no sign-in needed).
class SlidesDatasource {
  SlidesDatasource(this._api);
  final ApiClient _api;

  Future<List<Slide>> load() async {
    final res = await _api.dio.get(ApiConstants.slideshow);
    return [for (final e in res.data as List) Slide.fromJson((e as Map).cast<String, dynamic>())];
  }
}
