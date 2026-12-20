import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import 'wallet_models.dart';

/// Deposits by FIB transfer and withdrawals (see the backend's /wallet routes).
class WalletDatasource {
  WalletDatasource(this._api);
  final ApiClient _api;

  Future<WalletOverview> overview() async {
    final res = await _api.dio.get(ApiConstants.wallet);
    return WalletOverview.fromJson((res.data as Map).cast<String, dynamic>());
  }

  /// Sends the receipt as bytes, so it works on the web too (no file paths there).
  Future<WalletRequest> deposit({
    required double amount,
    required String paymentNumber,
    required Uint8List receipt,
    required String filename,
    String? note,
  }) async {
    final form = FormData.fromMap({
      'amount': amount.toStringAsFixed(2),
      'paymentNumber': paymentNumber.trim(),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      'receipt': MultipartFile.fromBytes(receipt, filename: filename),
    });
    final res = await _api.dio.post(
      ApiConstants.walletDeposits,
      data: form,
      options: Options(
        contentType: 'multipart/form-data',
        sendTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    return WalletRequest.fromJson((res.data as Map).cast<String, dynamic>());
  }

  Future<WalletRequest> withdraw({
    required double amount,
    required String payoutAccount,
    String? payoutName,
    String? note,
  }) async {
    final res = await _api.dio.post(ApiConstants.walletWithdrawals, data: {
      'amount': double.parse(amount.toStringAsFixed(2)),
      'payoutAccount': payoutAccount.trim(),
      if (payoutName != null && payoutName.trim().isNotEmpty) 'payoutName': payoutName.trim(),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return WalletRequest.fromJson((res.data as Map).cast<String, dynamic>());
  }

  Future<WalletRequest> cancel(String id) async {
    final res = await _api.dio.post(ApiConstants.walletCancel(id));
    return WalletRequest.fromJson((res.data as Map).cast<String, dynamic>());
  }

  /// The receipt picture; private, so it comes through the signed-in client.
  Future<Uint8List> receipt(String id) async {
    final res = await _api.dio.get<List<int>>(
      ApiConstants.walletReceipt(id),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? const []);
  }
}
