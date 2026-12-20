/// How the app runs, decided from the admin panel's settings and the app's own
/// version. Pure code with no Flutter imports, so it is easy to test.
library;

/// From most to least restrictive.
enum AppMode {
  /// The admin closed the app; nothing but the maintenance screen.
  maintenance,

  /// This version is older than the released one and force update is on.
  updateRequired,

  /// Prices only: a version other than the released one (older, or newer and
  /// still in store review).
  demo,

  /// Full trading: this is the released version, or no version is set.
  full,
}

/// `GET /settings/app-config`.
class AppVersionConfig {
  const AppVersionConfig({
    this.androidVersion,
    this.iosVersion,
    this.forceUpdate = false,
    this.maintenance = false,
    this.maintenanceMessages = const {},
    this.androidStoreUrl,
    this.iosStoreUrl,
  });

  final String? androidVersion;
  final String? iosVersion;
  final bool forceUpdate;
  final bool maintenance;

  /// Admin's maintenance text by language code (en, ar, ckb); empty means
  /// the app's own wording.
  final Map<String, String> maintenanceMessages;
  final String? androidStoreUrl;
  final String? iosStoreUrl;

  factory AppVersionConfig.fromJson(Map<String, dynamic> j) {
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    return AppVersionConfig(
      androidVersion: text(j['androidVersion']),
      iosVersion: text(j['iosVersion']),
      forceUpdate: j['forceUpdate'] == true,
      maintenance: j['maintenance'] == true,
      maintenanceMessages: {
        for (final e in {
          'en': 'maintenanceMessageEn',
          'ar': 'maintenanceMessageAr',
          'ckb': 'maintenanceMessageCkb',
        }.entries)
          if (text(j[e.value]) != null) e.key: text(j[e.value])!,
      },
      androidStoreUrl: text(j['androidStoreUrl']),
      iosStoreUrl: text(j['iosStoreUrl']),
    );
  }

  Map<String, dynamic> toJson() => {
    'androidVersion': androidVersion,
    'iosVersion': iosVersion,
    'forceUpdate': forceUpdate,
    'maintenance': maintenance,
    'maintenanceMessageEn': maintenanceMessages['en'] ?? '',
    'maintenanceMessageAr': maintenanceMessages['ar'] ?? '',
    'maintenanceMessageCkb': maintenanceMessages['ckb'] ?? '',
    'androidStoreUrl': androidStoreUrl,
    'iosStoreUrl': iosStoreUrl,
  };

  /// The released version for this platform: iOS has its own, everything else
  /// (Android, and the web preview) follows Android.
  String? releasedVersionFor(String platform) => platform == 'ios' ? iosVersion : androidVersion;

  String? storeUrlFor(String platform) => platform == 'ios' ? iosStoreUrl : androidStoreUrl;

  /// The admin's message in [lang], else English, else null (use the app's own).
  String? maintenanceMessageFor(String lang) => maintenanceMessages[lang] ?? maintenanceMessages['en'];
}

/// Compares version names part by part as numbers, so 1.0.10 is newer than
/// 1.0.9. A build suffix (+4) is ignored and missing parts count as 0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('+').first.trim().split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// Maintenance first, then force update, then demo or full. With no settings
/// at all (offline on first launch) it shows prices only: never trading for a
/// build the admin has not released.
AppMode resolveAppMode({required AppVersionConfig? config, required String platform, required String version}) {
  if (config == null) return AppMode.demo;
  if (config.maintenance) return AppMode.maintenance;
  final released = config.releasedVersionFor(platform);
  if (released == null) return AppMode.full;
  final order = compareVersions(version, released);
  if (order == 0) return AppMode.full;
  if (order < 0 && config.forceUpdate) return AppMode.updateRequired;
  return AppMode.demo;
}

/// True when a newer version is released than this one (shown as a hint in
/// prices-only mode when the update is not forced).
bool isUpdateAvailable({required AppVersionConfig? config, required String platform, required String version}) {
  final released = config?.releasedVersionFor(platform);
  return released != null && compareVersions(version, released) < 0;
}
