import 'package:dio/dio.dart';
import '../../l10n/app_localizations.dart';

/// The server's error `code` (phone_taken, otp_invalid, ...), if any.
String? apiErrorCode(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map && data['code'] != null) return data['code'].toString();
  }
  return null;
}

/// Digits of the signup code; sent with resend_too_soon so the code screen
/// can open with the right number of boxes.
int? apiCodeLength(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map && data['code_length'] is num) return (data['code_length'] as num).toInt();
  }
  return null;
}

int? apiRetryAfter(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map && data['retry_after'] is num) return (data['retry_after'] as num).toInt();
  }
  return null;
}

/// A message for the user, in their language.
String apiErrorText(AppLocalizations t, Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map) {
      final code = data['code']?.toString();
      if (code != null) {
        final key = 'err_$code';
        final text = t.tr(key, args: {
          'seconds': '${data['retry_after'] ?? 60}',
          'left': '${data['attempts_left'] ?? ''}',
          'balance': _money(data['balance']),
          'needed': _money(data['needed']),
          'limit': '${data['limit'] ?? ''}',
        });
        if (text != key) return text;
      }
      // The rate limiter answers 429 without a code, the upload limit 413.
      if (error.response?.statusCode == 429) return t.tr('err_rate_limited');
      if (error.response?.statusCode == 413) return t.tr('err_file_too_big');
      final msg = data['message'];
      if (msg is List && msg.isNotEmpty) return msg.join('\n');
      if (msg is String && msg.isNotEmpty) return msg;
    }
    if (error.response?.statusCode == 429) return t.tr('err_rate_limited');
    if (error.response?.statusCode == 413) return t.tr('err_file_too_big');
    if (error.response == null) return t.tr('err_connection');
  }
  return t.tr('err_generic');
}

String _money(Object? v) => v is num ? '\$${v.toStringAsFixed(2)}' : '';
