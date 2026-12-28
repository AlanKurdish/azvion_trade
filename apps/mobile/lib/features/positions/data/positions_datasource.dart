import '../../../core/network/api_client.dart';
import '../../../core/constants/api_constants.dart';

class PositionsDatasource {
  final ApiClient _apiClient;
  PositionsDatasource(this._apiClient);

  /// The open trades, each `symbol` with the pair its price is compared with (`compare`), if any.
  Future<List<dynamic>> getOpenPositions() async {
    final pairs = _compared(); // meanwhile
    final trades = (await _apiClient.dio.get(ApiConstants.openTrades)).data;
    if (trades is! List) return [];
    final compared = await pairs;
    for (final trade in trades) {
      final symbol = trade['symbol'];
      if (symbol is Map) symbol['compare'] = compared[trade['symbolId']];
    }
    return trades;
  }

  /// What the price of each pair is compared with, by the id of the pair. The trades themselves
  /// don't tell, and are shown without it when the pairs cannot be loaded.
  Future<Map<Object?, Object?>> _compared() async {
    try {
      final pairs = (await _apiClient.dio.get(ApiConstants.symbols)).data;
      return {if (pairs is List) for (final pair in pairs) pair['id']: pair['compare']};
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>> getHistory({int page = 1, int limit = 20, DateTime? fromDate, DateTime? toDate}) async {
    final params = <String, dynamic>{'page': page, 'limit': limit};
    if (fromDate != null) params['fromDate'] = fromDate.toIso8601String().split('T')[0];
    if (toDate != null) params['toDate'] = toDate.toIso8601String().split('T')[0];
    final response = await _apiClient.dio.get(
      ApiConstants.tradeHistory,
      queryParameters: params,
    );
    final data = response.data;
    if (data is Map<String, dynamic>) return data;
    return {'trades': [], 'total': 0, 'page': page};
  }

  Future<Map<String, dynamic>> getStats() async {
    final response = await _apiClient.dio.get(ApiConstants.dashboard);
    final data = response.data;
    if (data is Map<String, dynamic>) return data;
    return {};
  }

  Future<Map<String, dynamic>> closeTrade(String tradeId) async {
    final response = await _apiClient.dio.post(ApiConstants.closeTrade(tradeId));
    return response.data;
  }
}
