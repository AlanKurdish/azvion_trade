import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';

/// Pictures in tests: those in [broken] are missing on the server, those in [there] load
/// (inside tester.runAsync), and the rest are still on their way.
class FakePictures extends HttpOverrides {
  static final broken = <String>{};
  static final there = <String>{};

  /// Call it before the first picture of the test file is drawn.
  static void install() => HttpOverrides.global = FakePictures();

  /// Nothing broken, and nothing kept from the test before.
  static void reset() {
    broken.clear();
    there.clear();
    forget();
  }

  /// Asks the server again for a picture that was already on its way.
  static void forget() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client();
}

class _Client implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    if (FakePictures.broken.contains(url.path)) return Future.value(_Request(const []));
    if (FakePictures.there.contains(url.path)) return Future.value(_Request(_dot));
    return Completer<HttpClientRequest>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A picture of one pixel.
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _Request implements HttpClientRequest {
  _Request(this.picture);

  final List<int> picture;

  @override
  Future<HttpClientResponse> close() async => _Response(picture);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.picture);

  final List<int> picture;

  @override
  int get statusCode => picture.isEmpty ? HttpStatus.notFound : HttpStatus.ok;

  @override
  int get contentLength => picture.length;

  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(picture).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
