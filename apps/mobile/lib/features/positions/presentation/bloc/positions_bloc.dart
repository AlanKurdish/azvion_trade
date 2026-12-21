import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import '../../data/positions_datasource.dart';
import '../../../../core/network/websocket_client.dart';

// Events
abstract class PositionsEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class LoadOpenPositions extends PositionsEvent {}

class LoadHistory extends PositionsEvent {
  final int page;
  final DateTime? fromDate;
  final DateTime? toDate;
  LoadHistory({this.page = 1, this.fromDate, this.toDate});
}

class ClosePositionRequested extends PositionsEvent {
  final String tradeId;
  ClosePositionRequested(this.tradeId);
}

class _PnlUpdated extends PositionsEvent {
  final Map<String, dynamic> data;
  _PnlUpdated(this.data);
}

class _PriceUpdated extends PositionsEvent {
  final Map<String, dynamic> data;
  _PriceUpdated(this.data);
}

// States
abstract class PositionsState extends Equatable {
  @override
  List<Object?> get props => [];
}

class PositionsInitial extends PositionsState {}

class PositionsLoading extends PositionsState {}

class OpenPositionsLoaded extends PositionsState {
  final List<dynamic> positions;
  final Map<String, Map<String, dynamic>> livePnl; // tradeId -> pnl data
  final Map<String, Map<String, dynamic>> livePrices; // symbolId, or mtSymbol without a formula -> price data
  final String? closingTradeId;

  OpenPositionsLoaded({
    required this.positions,
    this.livePnl = const {},
    this.livePrices = const {},
    this.closingTradeId,
  });

  OpenPositionsLoaded copyWith({
    List<dynamic>? positions,
    Map<String, Map<String, dynamic>>? livePnl,
    Map<String, Map<String, dynamic>>? livePrices,
    String? closingTradeId,
  }) {
    return OpenPositionsLoaded(
      positions: positions ?? this.positions,
      livePnl: livePnl ?? this.livePnl,
      livePrices: livePrices ?? this.livePrices,
      closingTradeId: closingTradeId,
    );
  }

  @override
  List<Object?> get props => [positions, livePnl, livePrices, closingTradeId];
}

class HistoryLoaded extends PositionsState {
  final List<dynamic> trades;
  final int total;
  final int page;
  final Map<String, dynamic> stats;

  HistoryLoaded({required this.trades, required this.total, required this.page, this.stats = const {}});

  @override
  List<Object?> get props => [trades, total, page, stats];
}

class PositionsError extends PositionsState {
  final String message;
  PositionsError(this.message);
}

// Bloc
class PositionsBloc extends Bloc<PositionsEvent, PositionsState> {
  final PositionsDatasource _datasource;
  final WebSocketClient _wsClient;
  StreamSubscription? _pnlSub;
  StreamSubscription? _priceSub;
  StreamSubscription? _tradeOpenedSub;
  StreamSubscription? _tradeClosedSub;
  final Set<String> _subscribedTradeIds = {};
  final Set<String> _subscribedSymbols = {};

  /// The history the user is looking at; null while the open trades are shown.
  LoadHistory? _history;

  PositionsBloc(this._datasource, this._wsClient) : super(PositionsInitial()) {
    on<LoadOpenPositions>(_onLoadOpen);
    on<LoadHistory>(_onLoadHistory);
    on<ClosePositionRequested>(_onClose);
    on<_PnlUpdated>(_onPnlUpdated);
    on<_PriceUpdated>(_onPriceUpdated);

    // Subscribe to WS events
    _pnlSub = _wsClient.on('trade:pnl').listen((data) {
      if (data is Map<String, dynamic>) {
        add(_PnlUpdated(data));
      }
    });
    _priceSub = _wsClient.on('price:update').listen((data) {
      if (data is Map<String, dynamic>) {
        add(_PriceUpdated(data));
      }
    });

    // Auto-reload when trades are opened or closed
    _tradeOpenedSub = _wsClient.on('trade:opened').listen((_) => _reload());
    _tradeClosedSub = _wsClient.on('trade:closed').listen((_) => _reload());
  }

  /// Loads again the list the user is looking at, open trades or history.
  void _reload() => add(_history ?? LoadOpenPositions());

  Future<void> _onLoadOpen(LoadOpenPositions event, Emitter<PositionsState> emit) async {
    _history = null;
    // Keep existing pnl/price data if reloading
    final existingPnl = state is OpenPositionsLoaded ? (state as OpenPositionsLoaded).livePnl : <String, Map<String, dynamic>>{};
    final existingPrices = state is OpenPositionsLoaded ? (state as OpenPositionsLoaded).livePrices : <String, Map<String, dynamic>>{};

    if (state is! OpenPositionsLoaded) emit(PositionsLoading());

    try {
      final positions = await _datasource.getOpenPositions();
      if (_history != null) return; // The user went on to the history meanwhile.

      // Subscribe to trade P&L for new trades
      for (final trade in positions) {
        final tradeId = trade['id']?.toString() ?? '';
        if (tradeId.isNotEmpty && !_subscribedTradeIds.contains(tradeId)) {
          _wsClient.subscribeTrade(tradeId);
          _subscribedTradeIds.add(tradeId);
        }
        // Subscribe to price for the symbol
        final mtSymbol = trade['symbol']?['mtSymbol']?.toString() ?? '';
        if (mtSymbol.isNotEmpty && !_subscribedSymbols.contains(mtSymbol)) {
          _wsClient.subscribePrices([mtSymbol]);
          _subscribedSymbols.add(mtSymbol);
        }
      }

      emit(OpenPositionsLoaded(
        positions: positions,
        livePnl: Map.from(existingPnl),
        livePrices: Map.from(existingPrices),
      ));
    } catch (e) {
      if (_history != null) return;
      emit(PositionsError(e.toString()));
    }
  }

  Future<void> _onLoadHistory(LoadHistory event, Emitter<PositionsState> emit) async {
    final again = identical(_history, event) && state is HistoryLoaded;
    _history = event;
    if (!again) emit(PositionsLoading());
    try {
      final results = await Future.wait([
        _datasource.getHistory(
          page: event.page,
          fromDate: event.fromDate,
          toDate: event.toDate,
        ),
        _datasource.getStats(),
      ]);
      if (!identical(_history, event)) return; // Something else is shown by now.
      final data = results[0];
      final stats = results[1];
      emit(HistoryLoaded(
        trades: (data['trades'] as List?) ?? [],
        total: (data['total'] as int?) ?? 0,
        page: (data['page'] as int?) ?? 1,
        stats: stats,
      ));
    } catch (e) {
      if (!identical(_history, event)) return;
      emit(PositionsError(e.toString()));
    }
  }

  Future<void> _onClose(ClosePositionRequested event, Emitter<PositionsState> emit) async {
    if (state is OpenPositionsLoaded) {
      final s = state as OpenPositionsLoaded;
      emit(s.copyWith(closingTradeId: event.tradeId));
      try {
        await _datasource.closeTrade(event.tradeId);
        // Unsubscribe from closed trade
        _wsClient.unsubscribeTrade(event.tradeId);
        _subscribedTradeIds.remove(event.tradeId);
        _reload();
      } catch (e) {
        if (_history == null) emit(s.copyWith(closingTradeId: null));
      }
    }
  }

  void _onPnlUpdated(_PnlUpdated event, Emitter<PositionsState> emit) {
    if (state is OpenPositionsLoaded) {
      final s = state as OpenPositionsLoaded;
      final tradeId = event.data['tradeId']?.toString() ?? '';
      if (tradeId.isEmpty) return;
      final updated = Map<String, Map<String, dynamic>>.from(s.livePnl);
      updated[tradeId] = event.data;
      emit(s.copyWith(livePnl: updated));
    }
  }

  void _onPriceUpdated(_PriceUpdated event, Emitter<PositionsState> emit) {
    if (state is OpenPositionsLoaded) {
      final s = state as OpenPositionsLoaded;
      final symbol = event.data['symbol']?.toString() ?? '';
      if (symbol.isEmpty) return;
      final updated = Map<String, Map<String, dynamic>>.from(s.livePrices);
      // Many custom pairs follow one MT5 symbol, each with its own price and id. Only the price
      // of a symbol without a formula comes without an id.
      updated[event.data['symbolId']?.toString() ?? symbol] = event.data;
      emit(s.copyWith(livePrices: updated));
    }
  }

  @override
  Future<void> close() {
    _pnlSub?.cancel();
    _priceSub?.cancel();
    _tradeOpenedSub?.cancel();
    _tradeClosedSub?.cancel();
    for (final id in _subscribedTradeIds) {
      _wsClient.unsubscribeTrade(id);
    }
    if (_subscribedSymbols.isNotEmpty) {
      _wsClient.unsubscribePrices(_subscribedSymbols.toList());
    }
    return super.close();
  }
}
