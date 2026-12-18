import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../../config/app_config.dart';
import '../error/failures.dart';

class HttpHelper {
  final http.Client _client;

  HttpHelper({http.Client? client}) : _client = client ?? http.Client();

  Uri _buildUri(String endpoint, [Map<String, dynamic>? queryParameters]) {
    final uri = Uri.parse('${AppConfig.baseUrl}$endpoint');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      return uri.catchQueryParameters(queryParameters);
    }
    return uri;
  }

  Future<dynamic> get(String endpoint, {Map<String, dynamic>? queryParameters}) async {
    try {
      final uri = _buildUri(endpoint, queryParameters);
      final response = await _client.get(uri).timeout(
            Duration(seconds: AppConfig.requestTimeoutSeconds),
          );
      return _handleResponse(response);
    } on SocketException {
      throw const NetworkFailure();
    } on TimeoutException {
      throw const TimeoutFailure();
    } on http.ClientException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw UnknownFailure(e.toString());
    }
  }

  Future<dynamic> post(String endpoint, {Object? body}) async {
    try {
      final uri = _buildUri(endpoint);
      final response = await _client
          .post(
            uri,
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(
            Duration(seconds: AppConfig.requestTimeoutSeconds),
          );
      return _handleResponse(response);
    } on SocketException {
      throw const NetworkFailure();
    } on TimeoutException {
      throw const TimeoutFailure();
    } on http.ClientException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw UnknownFailure(e.toString());
    }
  }

  Future<dynamic> put(String endpoint, {Object? body}) async {
    try {
      final uri = _buildUri(endpoint);
      final response = await _client
          .put(
            uri,
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(
            Duration(seconds: AppConfig.requestTimeoutSeconds),
          );
      return _handleResponse(response);
    } on SocketException {
      throw const NetworkFailure();
    } on TimeoutException {
      throw const TimeoutFailure();
    } on http.ClientException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw UnknownFailure(e.toString());
    }
  }

  Future<dynamic> delete(String endpoint) async {
    try {
      final uri = _buildUri(endpoint);
      final response = await _client.delete(uri).timeout(
            Duration(seconds: AppConfig.requestTimeoutSeconds),
          );
      return _handleResponse(response);
    } on SocketException {
      throw const NetworkFailure();
    } on TimeoutException {
      throw const TimeoutFailure();
    } on http.ClientException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw UnknownFailure(e.toString());
    }
  }

  dynamic _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      return jsonDecode(response.body);
    } else {
      throw ServerFailure(response.statusCode, 'Server error: ${response.statusCode}');
    }
  }
}

extension on Uri {
  Uri catchQueryParameters(Map<String, dynamic> params) {
    final queryParams = Map<String, String>.from(
      queryParametersAll.map((key, value) => MapEntry(key, value.last)),
    );
    params.forEach((key, value) {
      if (value != null) {
        queryParams[key] = value.toString();
      }
    });
    return replace(queryParameters: queryParams);
  }
}
