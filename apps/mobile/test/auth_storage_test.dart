import 'dart:typed_data';

import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [status].
class StatusAdapter implements HttpClientAdapter {
  StatusAdapter(this.status);
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{}',
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const signedIn = {
  'access_token': 'old-access',
  'refresh_token': 'old-refresh',
  'user_role': 'USER',
  'app_language': 'ar',
  'app_config_cache': '{"androidVersion":"1.0.3"}',
};

const deviceOnly = {'app_language': 'ar', 'app_config_cache': '{"androidVersion":"1.0.3"}'};

void main() {
  testWidgets('an expired login signs out but keeps the language and app settings', (tester) async {
    FlutterSecureStorage.setMockInitialValues(Map.of(signedIn));
    final client = ApiClient()..dio.httpClientAdapter = StatusAdapter(401);

    await tester.runAsync(() async {
      // 401, then the token refresh fails (tests get no network): signed out.
      await expectLater(client.dio.get('/auth/me'), throwsA(isA<DioException>()));
      expect(await const FlutterSecureStorage().readAll(), deviceOnly);
    });
  });

  testWidgets('logging out keeps the language and app settings', (tester) async {
    FlutterSecureStorage.setMockInitialValues(Map.of(signedIn));
    final client = ApiClient()..dio.httpClientAdapter = StatusAdapter(200);

    await tester.runAsync(() async {
      await AuthRemoteDatasource(client).logout();
      expect(await const FlutterSecureStorage().readAll(), deviceOnly);
    });
  });
}
