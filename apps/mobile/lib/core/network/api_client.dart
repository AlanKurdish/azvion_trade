import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/api_constants.dart';
import 'auth_storage.dart';

class ApiClient {
  late final Dio dio;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  /// Sends the refresh call, without this client's interceptors.
  final Dio _refreshDio;
  Future<bool>? _refreshing;

  /// Marks a request that was already sent again with a new token.
  static const _resentKey = 'resent_after_refresh';

  ApiClient({Dio? refreshDio})
      : _refreshDio = refreshDio ?? Dio(BaseOptions(baseUrl: ApiConstants.baseUrl)) {
    dio = Dio(BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Content-Type': 'application/json'},
    ));

    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _storage.read(key: 'access_token');
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        final request = error.requestOptions;
        // A request that fails again with a fresh token is not sent a third time.
        if (error.response?.statusCode != 401 || request.extra[_resentKey] == true) {
          handler.next(error);
          return;
        }
        if (!await refreshSession()) {
          // The session can't be renewed: sign out, keep the language and settings.
          if (await _storage.read(key: 'refresh_token') != null) await clearAuthStorage(_storage);
          handler.next(error);
          return;
        }
        // Send it again. onRequest adds the new token.
        request.extra[_resentKey] = true;
        final body = request.data;
        // An upload form can be sent only once; a copy can be sent again.
        if (body is FormData) request.data = body.clone();
        try {
          handler.resolve(await dio.fetch(request));
        } on DioException catch (e) {
          // Must reach the caller, or the request would never finish.
          handler.next(e);
        } catch (e, s) {
          handler.next(DioException(requestOptions: request, error: e, stackTrace: s));
        }
      },
    ));
  }

  /// Gets new tokens with the saved refresh token. False when that did not
  /// work; nothing is removed then. Calls made meanwhile share one refresh.
  Future<bool> refreshSession() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<bool> _refresh() async {
    try {
      final refreshToken = await _storage.read(key: 'refresh_token');
      if (refreshToken == null) return false;

      final response = await _refreshDio.post(ApiConstants.refresh, data: {
        'refreshToken': refreshToken,
      });

      await _storage.write(
        key: 'access_token',
        value: response.data['accessToken'],
      );
      await _storage.write(
        key: 'refresh_token',
        value: response.data['refreshToken'],
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
