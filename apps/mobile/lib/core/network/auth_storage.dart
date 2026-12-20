import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What the device stores for the signed-in user.
const authStorageKeys = ['access_token', 'refresh_token', 'user_role'];

/// Signs the user out on this device: removes only the login keys, so the
/// chosen language and the saved app settings stay.
Future<void> clearAuthStorage(FlutterSecureStorage storage) async {
  for (final key in authStorageKeys) {
    await storage.delete(key: key);
  }
}
