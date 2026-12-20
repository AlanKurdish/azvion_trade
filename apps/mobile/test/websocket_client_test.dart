import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azin_forex/core/network/websocket_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Speaks just enough Socket.IO to act as the backend's /ws: guests and the
/// token 'new' are let in and get a price, any other token is refused.
class FakeServer {
  late HttpServer _http;
  final tokens = <String?>[];

  /// 'token:tradeId' for every trade a connection asked to follow.
  final trades = <String>[];

  String get url => 'http://localhost:${_http.port}/ws';

  Future<void> start() async {
    _http = await HttpServer.bind('localhost', 0);
    _http.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      ws.add('0${jsonEncode({'sid': 'e', 'upgrades': [], 'pingInterval': 25000, 'pingTimeout': 20000, 'maxPayload': 1000000})}');
      String? who;
      ws.listen((data) {
        if (data is! String) return;
        if (data.startsWith('42/ws,')) {
          final event = jsonDecode(data.substring(6)) as List;
          if (event.first == 'subscribe:trade') trades.add('$who:${(event[1] as Map)['tradeId']}');
          return;
        }
        if (!data.startsWith('40/ws')) return;
        final auth = data.contains('{') ? jsonDecode(data.substring(data.indexOf('{'))) as Map : const {};
        final token = auth['token'] as String?;
        tokens.add(token);
        who = token;
        ws.add('40/ws,${jsonEncode({'sid': 's'})}');
        final ok = token == null || token == 'new';
        ws.add('42/ws,${jsonEncode(['authenticated', {'success': ok, if (token == null) 'guest': true}])}');
        if (ok) {
          ws.add('42/ws,${jsonEncode(['price:update', {'symbol': 'XAUUSD', 'bid': 1}])}');
        } else {
          ws.add('41/ws,');
        }
      });
    });
  }

  Future<void> stop() => _http.close(force: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test answers every request itself; these need the real network.
  HttpOverrides.global = null;

  late FakeServer server;
  late WebSocketClient client;
  var renewals = 0;

  setUp(() async {
    renewals = 0;
    server = FakeServer();
    await server.start();
  });
  tearDown(() async {
    client.disconnect();
    await server.stop();
  });

  Future<void> firstPrice() => client.on('price:update').first.timeout(const Duration(seconds: 8));

  test('an expired login is renewed and the connection goes on', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'old'});
    client = WebSocketClient(
      url: server.url,
      renewLogin: () async {
        renewals++;
        await const FlutterSecureStorage().write(key: 'access_token', value: 'new');
        return true;
      },
    );
    final price = firstPrice();
    client.subscribeTrade('t1');
    client.subscribeTrade('t2');
    client.unsubscribeTrade('t2');
    await client.connect();
    await price;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.tokens, ['old', 'new']);
    // Live P/L goes on too: the new connection follows the same trades.
    expect(server.trades, contains('new:t1'));
    expect(server.trades, isNot(contains('new:t2')));
    expect(renewals, 1);
    expect(client.isConnected, isTrue);
  });

  test('prices go on as a guest when the login cannot be renewed', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'old'});
    client = WebSocketClient(url: server.url, renewLogin: () async => false);
    final price = firstPrice();
    await client.connect();
    await price;
    expect(server.tokens, ['old', null]);
    // Not counted as connected, so the next app resume tries the login again.
    expect(client.isConnected, isFalse);
  });

  test('a renewed login that is refused too ends as a guest, not in a loop', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'old'});
    client = WebSocketClient(
      url: server.url,
      renewLogin: () async {
        renewals++;
        return true;
      },
    );
    final price = firstPrice();
    await client.connect();
    await price;
    expect(server.tokens, ['old', 'old', null]);
    expect(renewals, 1);
  });

  test('logging out while the login is being renewed stays disconnected', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'old'});
    final asked = Completer<void>();
    final answer = Completer<bool>();
    client = WebSocketClient(
      url: server.url,
      renewLogin: () {
        asked.complete();
        return answer.future;
      },
    );
    await client.connect();
    await asked.future.timeout(const Duration(seconds: 8));
    client.disconnect();
    answer.complete(true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.tokens, ['old']);
  });
}
