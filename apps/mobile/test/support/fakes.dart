import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:azin_forex/core/network/api_client.dart';
import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:dio/dio.dart';

/// The backend in memory: the answer of each path, or 404 where there is none.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.answers);

  final Map<String, Object> answers;
  final calls = <String>[];

  int callsTo(String path) => calls.where((p) => p == path).length;

  /// The app's own client, talking to this server.
  ApiClient client() => ApiClient()..dio.httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add(options.path);
    final answer = answers[options.path];
    return ResponseBody.fromString(
      jsonEncode(answer ?? {'message': 'Not found'}),
      answer == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The live connection, with its events sent by the test.
class FakeSocket implements WebSocketClient {
  final _events = <String, StreamController<dynamic>>{};
  final trades = <String>{};

  void send(String event, [Object? data]) => _events.putIfAbsent(event, StreamController.broadcast).add(data);

  @override
  Stream<dynamic> on(String event) => _events.putIfAbsent(event, StreamController.broadcast).stream;

  @override
  bool get isConnected => true;

  @override
  Future<void> connect() async {}

  @override
  void subscribeTrade(String tradeId) => trades.add(tradeId);

  @override
  void unsubscribeTrade(String tradeId) => trades.remove(tradeId);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
