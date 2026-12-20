import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../constants/api_constants.dart';
import 'app_gate.dart';

export 'app_gate.dart' show AppMode;

/// The admin panel's app settings (released version, force update,
/// maintenance) and the mode they put this build in.
///
/// Loaded at start (the saved copy first, so the app opens at once), again
/// when the app comes back to the foreground or every few minutes while open,
/// and retried every 20 seconds while the server can't be reached. The last
/// good settings are kept on the device, so going offline never unlocks
/// trading.
class AppConfig extends ChangeNotifier {
  AppConfig({
    Future<Map<String, dynamic>> Function()? fetch,
    FlutterSecureStorage? storage,
    Future<String> Function()? readVersion,
    String? platform,
  }) : _fetch = fetch ?? _fetchFromServer,
       _storage = storage ?? const FlutterSecureStorage(),
       _readVersion = readVersion ?? _versionFromPackage,
       platform = platform ?? _currentPlatform();

  static const _cacheKey = 'app_config_cache';
  static const retryDelay = Duration(seconds: 20);
  static const firstLoadWait = Duration(seconds: 5);

  final Future<Map<String, dynamic>> Function() _fetch;
  final FlutterSecureStorage _storage;
  final Future<String> Function() _readVersion;

  /// 'android', 'ios' or 'web'.
  final String platform;

  AppVersionConfig? _config;
  String _version = '';
  bool _loaded = false;
  Future<void>? _loading;
  Timer? _retry;

  bool get isLoaded => _loaded;

  /// This build's version name, e.g. 1.0.3.
  String get version => _version;
  AppVersionConfig? get config => _config;

  AppMode get mode => resolveAppMode(config: _config, platform: platform, version: _version);

  /// Prices only (no login, no trading).
  bool get demoMode => mode == AppMode.demo;

  bool get updateAvailable => isUpdateAvailable(config: _config, platform: platform, version: _version);

  String? get releasedVersion => _config?.releasedVersionFor(platform);
  String? get storeUrl => _config?.storeUrlFor(platform);
  String? maintenanceMessage(String lang) => _config?.maintenanceMessageFor(lang);

  Future<void> load() => _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> refresh() => load();

  Future<void> _load() async {
    if (_version.isEmpty) {
      try {
        _version = await _readVersion();
      } catch (_) {
        _version = '0';
      }
    }
    // First start: the saved copy lets the app open at once; the server's
    // answer replaces it when it comes.
    if (!_loaded && _config == null) {
      try {
        final saved = await _storage.read(key: _cacheKey);
        if (saved != null) {
          _config = AppVersionConfig.fromJson(jsonDecode(saved) as Map<String, dynamic>);
          _markLoaded();
        }
      } catch (_) {}
    }
    // Nothing saved: don't hold the splash longer than [firstLoadWait]; the app
    // opens with prices only and switches when the answer arrives.
    final giveUp = _loaded ? null : Timer(firstLoadWait, _markLoaded);
    try {
      final json = await _fetch();
      _config = AppVersionConfig.fromJson(json);
      _retry?.cancel();
      _retry = null;
      unawaited(_storage.write(key: _cacheKey, value: jsonEncode(_config!.toJson())).catchError((_) {}));
    } catch (_) {
      // Offline or server down: keep what we have (else prices only) and try
      // again shortly.
      _retry?.cancel();
      _retry = Timer(retryDelay, () {
        _retry = null;
        load();
      });
    } finally {
      giveUp?.cancel();
      _loaded = true;
      notifyListeners();
    }
  }

  void _markLoaded() {
    if (_loaded) return;
    _loaded = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  /// A plain client on purpose: the shared one adds the login token and, on a
  /// 401, signs the user out and clears the device storage. This route is
  /// public, and an older server answers 401 for it (it falls through to the
  /// admin-only settings route), which must not log anyone out.
  static Future<Map<String, dynamic>> _fetchFromServer() async {
    final dio = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    final response = await dio.get(ApiConstants.appConfig);
    final data = response.data;
    if (data is! Map) throw const FormatException('app-config is not an object');
    return Map<String, dynamic>.from(data);
  }

  static Future<String> _versionFromPackage() async => (await PackageInfo.fromPlatform()).version;

  static String _currentPlatform() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => 'web',
    };
  }
}

final appConfig = AppConfig();
