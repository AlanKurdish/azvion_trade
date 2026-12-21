import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/api_constants.dart';

class WebSocketClient {
  WebSocketClient({this.renewLogin, String? url}) : _url = url ?? ApiConstants.wsUrl;

  /// Gets a new login token when the server rejects the saved one (it lasts
  /// only 15 minutes). True when a new one was saved.
  final Future<bool> Function()? renewLogin;
  final String _url;

  io.Socket? _socket;

  /// Goes up with every connect and disconnect, so work that was waiting for
  /// an older one can tell it is out of date.
  int _attempt = 0;
  bool _renewed = false;

  /// Connected without the saved login, because it was rejected.
  bool _guestFallback = false;

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final _controllers = <String, StreamController<dynamic>>{};

  // Tracks currently wanted price subscriptions so they can be re-sent
  // on every connect / reconnect automatically.
  List<String> _activeSubscriptions = [];

  // Trades whose live P/L is wanted; the server forgets them on a disconnect.
  final _activeTrades = <String>{};

  /// False while connected only as a guest after a rejected login, so the next
  /// app resume tries the login again.
  bool get isConnected => (_socket?.connected ?? false) && !_guestFallback;

  Future<void> connect() {
    _renewed = false;
    return _open();
  }

  Future<void> _open({bool asGuest = false}) async {
    final attempt = ++_attempt;
    // Dispose previous socket if exists (but keep controllers alive)
    _close();
    _guestFallback = asGuest;

    final token = asGuest ? null : await _storage.read(key: 'access_token');
    if (attempt != _attempt) return;

    final builder = io.OptionBuilder()
        .setTransports(['websocket', 'polling'])
        .enableReconnection()
        // Effectively infinite — lifecycle observer also kicks reconnects
        // when the app resumes from background, but socket.io should keep
        // trying on its own too.
        .setReconnectionAttempts(0x7fffffff)
        .setReconnectionDelay(2000)
        .setReconnectionDelayMax(15000)
        .setRandomizationFactor(0.3)
        .enableForceNew()
        .disableAutoConnect();

    if (token != null) {
      builder.setAuth({'token': token});
    }

    print('[WS] Connecting to $_url (token: ${token != null ? 'yes' : 'no'})');

    _socket = io.io(_url, builder.build());

    _socket!.onConnect((_) {
      print('[WS] Connected to $_url');
      // Re-subscribe to any previously requested price symbols.
      // This handles both the initial case (HTTP symbols arrived before WS
      // connected) and reconnect scenarios.
      if (_activeSubscriptions.isNotEmpty) {
        print('[WS] Re-subscribing to prices: $_activeSubscriptions');
        _socket?.emit('subscribe:prices', {'symbols': _activeSubscriptions});
      }
      for (final id in _activeTrades) {
        _socket?.emit('subscribe:trade', {'tradeId': id});
      }
      // For pages that load again what they may have missed.
      _emit('connected', null);
    });

    _socket!.onDisconnect((reason) {
      print('[WS] Disconnected: $reason');
    });

    _socket!.onConnectError((error) {
      print('[WS] Connection error: $error');
    });

    _socket!.onError((error) {
      print('[WS] Error: $error');
    });

    _socket!.on('authenticated', (data) {
      if (data is Map && data['success'] == true) {
        print('[WS] Authenticated (guest: ${data['guest'] ?? false})');
        _renewed = false;
      } else {
        print('[WS] Auth failed, renewing the login');
        unawaited(_onRejected(attempt));
      }
    });

    // Price updates (room-based, after subscribe:prices)
    _socket!.on('price:update', (data) {
      _emit('price:update', data);
    });

    // Price broadcast (all clients, no subscription needed)
    _socket!.on('price:update:all', (data) {
      if (data is List) {
        for (final p in data) {
          _emit('price:update', p);
        }
      } else if (data is Map) {
        _emit('price:update', data);
      }
    });

    // Trade P&L
    _socket!.on('trade:pnl', (data) {
      _emit('trade:pnl', data);
    });

    // Trade events
    _socket!.on('trade:opened', (data) {
      _emit('trade:opened', data);
    });

    _socket!.on('trade:closed', (data) {
      _emit('trade:closed', data);
    });

    _socket!.on('balance:updated', (data) {
      _emit('balance:updated', data);
    });

    // A deposit or withdrawal request changed (admin decision, etc.)
    _socket!.on('wallet:updated', (data) {
      _emit('wallet:updated', data);
    });

    // The admin changed the gold prices page
    _socket!.on('gold:updated', (data) {
      _emit('gold:updated', data);
    });

    // The gold prices that follow the market, about once a second
    _socket!.on('gold:prices', (data) {
      _emit('gold:prices', data);
    });

    // Online users count
    _socket!.on('online:count', (data) {
      _emit('online:count', data);
    });

    _socket!.connect();
  }

  /// The server refused the token: renew it once and connect again, or stay on
  /// prices only, which needs no login.
  Future<void> _onRejected(int attempt) async {
    final renew = renewLogin;
    if (!_renewed && renew != null) {
      _renewed = true;
      final ok = await renew().catchError((_) => false);
      if (attempt != _attempt) return;
      if (ok) return _open();
    }
    // Let the socket finish the event it is handling before it is closed.
    await Future<void>.delayed(Duration.zero);
    if (attempt != _attempt) return;
    await _open(asGuest: true);
  }

  void disconnect() {
    _attempt++;
    _guestFallback = false;
    _close();
  }

  void _close() {
    _socket?.clearListeners();
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
  }

  Stream<dynamic> on(String event) {
    _controllers[event] ??= StreamController<dynamic>.broadcast();
    return _controllers[event]!.stream;
  }

  void subscribePrices(List<String> mtSymbols) {
    _activeSubscriptions = mtSymbols;
    print('[WS] Subscribing to prices: $mtSymbols (connected: ${_socket?.connected ?? false})');
    if (_socket?.connected == true) {
      _socket!.emit('subscribe:prices', {'symbols': mtSymbols});
    }
    // If not yet connected the onConnect handler above will send this once the
    // socket finishes its handshake, so nothing is lost.
  }

  void unsubscribePrices(List<String> mtSymbols) {
    _activeSubscriptions = [];
    _socket?.emit('unsubscribe:prices', {'symbols': mtSymbols});
  }

  void subscribeTrade(String tradeId) {
    _activeTrades.add(tradeId);
    // If not connected, the onConnect handler sends it.
    if (_socket?.connected == true) {
      _socket!.emit('subscribe:trade', {'tradeId': tradeId});
    }
  }

  void unsubscribeTrade(String tradeId) {
    _activeTrades.remove(tradeId);
    if (_socket?.connected == true) {
      _socket!.emit('unsubscribe:trade', {'tradeId': tradeId});
    }
  }

  void _emit(String event, dynamic data) {
    _controllers[event]?.add(data);
  }
}
