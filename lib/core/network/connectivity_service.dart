import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';

class ConnectivityService {
  final InternetConnection _connectionChecker;

  ConnectivityService({InternetConnection? connectionChecker})
      : _connectionChecker = connectionChecker ?? InternetConnection();

  Future<bool> get hasConnection async {
    return await _connectionChecker.hasInternetAccess;
  }

  Stream<bool> get onConnectivityChanged {
    return _connectionChecker.onStatusChange.map((status) {
      return status == InternetStatus.connected;
    });
  }
}
