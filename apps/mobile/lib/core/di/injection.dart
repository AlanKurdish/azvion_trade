import 'package:get_it/get_it.dart';
import '../currency/currency_prefs.dart';
import '../network/api_client.dart';
import '../network/websocket_client.dart';
import '../../features/auth/data/datasources/auth_remote_datasource.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/dashboard/data/dashboard_datasource.dart';
import '../../features/dashboard/presentation/bloc/dashboard_bloc.dart';
import '../../features/trade/data/trade_datasource.dart';
import '../../features/trade/presentation/bloc/symbols_bloc.dart';
import '../../features/trade/presentation/bloc/trade_bloc.dart';
import '../../features/positions/data/positions_datasource.dart';
import '../../features/positions/presentation/bloc/positions_bloc.dart';
import '../../features/profile/data/profile_datasource.dart';
import '../../features/profile/presentation/bloc/profile_bloc.dart';
import '../../features/wallet/data/wallet_datasource.dart';
import '../../features/gold_prices/data/gold_prices_datasource.dart';
import '../../features/gold_prices/data/product_prefs.dart';
import '../../features/gold_prices/data/slides_datasource.dart';

final sl = GetIt.instance;

void initDependencies() {
  // Core
  sl.registerLazySingleton<ApiClient>(() => ApiClient());
  sl.registerLazySingleton<WebSocketClient>(() => WebSocketClient(renewLogin: () => sl<ApiClient>().refreshSession()));

  sl.registerLazySingleton(() => CurrencyPrefs(prices: sl<WebSocketClient>().on('price:update')));

  // Auth
  sl.registerLazySingleton<AuthRemoteDatasource>(
    () => AuthRemoteDatasource(sl<ApiClient>()),
  );
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(sl<AuthRemoteDatasource>()),
  );
  sl.registerFactory(() => AuthBloc(sl<AuthRepository>(), sl<WebSocketClient>()));

  // Dashboard
  sl.registerLazySingleton(() => DashboardDatasource(sl<ApiClient>()));
  sl.registerFactory(() => DashboardBloc(sl<DashboardDatasource>(), sl<WebSocketClient>()));

  // Trade
  sl.registerLazySingleton(() => TradeDatasource(sl<ApiClient>()));
  sl.registerFactory(() => SymbolsBloc(sl<TradeDatasource>()));
  sl.registerFactory(() => TradeBloc(sl<TradeDatasource>(), sl<WebSocketClient>()));

  // Positions
  sl.registerLazySingleton(() => PositionsDatasource(sl<ApiClient>()));
  sl.registerFactory(() => PositionsBloc(sl<PositionsDatasource>(), sl<WebSocketClient>()));

  // Profile
  sl.registerLazySingleton(() => ProfileDatasource(sl<ApiClient>()));
  sl.registerFactory(() => ProfileBloc(sl<ProfileDatasource>(), sl<WebSocketClient>()));

  // Wallet
  sl.registerLazySingleton(() => WalletDatasource(sl<ApiClient>()));

  // Home: the slideshow and the products
  sl.registerLazySingleton(() => SlidesDatasource(sl<ApiClient>()));
  sl.registerLazySingleton(() => GoldPricesDatasource(sl<ApiClient>()));
  sl.registerLazySingleton(() => ProductPrefs());
}
