import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../constants/api_endpoints.dart';
import '../errors/exceptions.dart';
import '../localization/locale_manager.dart';
import '../storage/token_storage.dart';

class ApiClient {
  ApiClient._();

  static const Duration _timeout = Duration(seconds: 45);

  static Future<bool>? _refreshing;

  static Uri _buildUri(
      String endpoint, {
        Map<String, dynamic>? queryParameters,
      }) {
    final uri = Uri.parse(
      '${ApiEndpoints.baseUrl}$endpoint',
    );

    if (queryParameters == null ||
        queryParameters.isEmpty) {
      return uri;
    }

    final mergedQueryParameters = <String, String>{
      ...uri.queryParameters,
      ...queryParameters.map(
            (key, value) => MapEntry(
          key,
          value.toString(),
        ),
      ),
    };

    return uri.replace(
      queryParameters: mergedQueryParameters,
    );
  }

  static Future<Map<String, String>> _headers({
    bool authenticated = false,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Accept-Language': LocaleManager.instance.languageCode,
    };

    if (authenticated) {
      final token =
      await TokenStorage.getAccessToken();

      if (token != null && token.isNotEmpty) {
        headers['Authorization'] =
        'Bearer $token';
      }
    }

    return headers;
  }

  static Future<bool> refreshSession() {
    return _refreshOnce();
  }

  static Future<Map<String, dynamic>> post(
      String endpoint, {
        Map<String, dynamic>? body,
        bool authenticated = false,
        Duration timeout = _timeout,
        Future<void>? abortTrigger,
      }) async {
    if (abortTrigger != null) {
      return _send(() async {
        final client = http.Client();
        try {
          final request = http.AbortableRequest(
            'POST', _buildUri(endpoint), abortTrigger: abortTrigger,
          );
          request.headers.addAll(await _headers(authenticated: authenticated));
          if (body != null) request.body = jsonEncode(body);
          return await http.Response.fromStream(await client.send(request));
        } finally {
          client.close();
        }
      }, authenticated: authenticated, timeout: timeout);
    }
    return _send(
          () async => http.post(
        _buildUri(endpoint),
        headers: await _headers(
          authenticated: authenticated,
        ),
        body: body == null ? null : jsonEncode(body),
      ),
      authenticated: authenticated,
      timeout: timeout,
    );
  }

  static Future<Map<String, dynamic>> get(
      String endpoint, {
        Map<String, dynamic>? queryParameters,
        bool authenticated = false,
      }) async {
    return _send(
          () async => http.get(
        _buildUri(
          endpoint,
          queryParameters: queryParameters,
        ),
        headers: await _headers(
          authenticated: authenticated,
        ),
      ),
      authenticated: authenticated,
    );
  }

  static Future<Map<String, dynamic>> put(
      String endpoint, {
        Map<String, dynamic>? body,
        bool authenticated = false,
      }) async {
    return _send(
          () async => http.put(
        _buildUri(endpoint),
        headers: await _headers(
          authenticated: authenticated,
        ),
        body: body == null ? null : jsonEncode(body),
      ),
      authenticated: authenticated,
    );
  }

  static Future<Map<String, dynamic>> delete(
      String endpoint, {
        Map<String, dynamic>? body,
        bool authenticated = false,
      }) async {
    return _send(
          () async => http.delete(
        _buildUri(endpoint),
        headers: await _headers(
          authenticated: authenticated,
        ),
        body: body == null ? null : jsonEncode(body),
      ),
      authenticated: authenticated,
    );
  }

  static Future<Map<String, dynamic>> multipart(
    String endpoint,
    Future<void> Function(http.MultipartRequest) populate,
  ) {
    return _send(() async {
      final request = http.MultipartRequest('POST', _buildUri(endpoint));
      request.headers.addAll(await _headers(authenticated: true));
      request.headers.remove('Content-Type');
      await populate(request);
      return http.Response.fromStream(await request.send());
    }, authenticated: true, timeout: const Duration(seconds: 90));
  }

  static Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request, {
    bool authenticated = false,
    Duration timeout = _timeout,
  }) async {
    final arabic = LocaleManager.instance.isArabic;
    try {
      var response = await request().timeout(timeout);
      if (authenticated && _requiresRefresh(response) && await _refreshOnce()) {
        response = await request().timeout(timeout);
      }
      return decodeResponse(response);
    } on TimeoutException {
      throw ServerException(arabic
          ? 'استغرق الخادم وقتًا طويلًا للرد. حاول مرة أخرى.'
          : 'The server did not respond in time. Please try again.');
    } on http.RequestAbortedException {
      rethrow;
    } on SocketException catch (error) {
      throw await _connectionError(arabic, error);
    } on http.ClientException {
      throw await _connectionError(arabic);
    } on HandshakeException {
      throw _unreachable(arabic);
    }
  }

  static bool _requiresRefresh(http.Response response) =>
      response.statusCode == 401 || _tokenFailure(response) != null;

  static String? _tokenFailure(http.Response response) {
    if (response.statusCode != 200) return null;
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['success'] != false) return null;
      final message = data['message'];
      if (message == 'Access token required' ||
          message == 'Invalid or expired token') {
        return message as String;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static Future<ApiException> _connectionError(
    bool arabic, [SocketException? error]
  ) async {
    var offline = const {50, 51, 100, 101, 10050, 10051}
        .contains(error?.osError?.errorCode);
    if (!offline) {
      try {
        offline = (await NetworkInterface.list()).isEmpty;
      } catch (_) {
        // Some platforms do not expose interface information.
      }
    }
    if (offline) {
      return NetworkException(arabic
          ? 'لا يوجد اتصال بالإنترنت. تحقق من اتصالك.'
          : 'No internet connection. Please check your network.');
    }
    return _unreachable(arabic);
  }

  static ServerException _unreachable(bool arabic) => ServerException(arabic
      ? 'تعذّر الوصول إلى الخادم. حاول مرة أخرى.'
      : 'Could not reach the server. Please try again.');

  static Future<bool> _refreshOnce() {
    final current = _refreshing;
    if (current != null) {
      return current;
    }

    final future = _tryRefreshToken();
    _refreshing = future;

    return future.whenComplete(() {
      _refreshing = null;
    });
  }

  static Future<bool> _tryRefreshToken() async {
    final refreshToken =
        await TokenStorage.getRefreshToken();

    if (refreshToken == null || refreshToken.isEmpty) {
      return false;
    }

    try {
      final response = await http
          .post(
            _buildUri(ApiEndpoints.refreshToken),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'refresh_token': refreshToken,
            }),
          )
          .timeout(_timeout);

      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          response.body.isEmpty) {
        return false;
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        return false;
      }

      Map<String, dynamic>? findTokenMap(dynamic value) {
        if (value is! Map) return null;
        final map = value.map(
          (key, value) => MapEntry(key.toString(), value),
        );

        final hasAccess = map['access_token'] != null ||
            map['accessToken'] != null ||
            map['token'] != null ||
            map['access'] != null;
        if (hasAccess) return map;

        for (final key in const [
          'data',
          'tokens',
          'auth',
          'result',
          'payload',
        ]) {
          final nested = findTokenMap(map[key]);
          if (nested != null) return nested;
        }
        return null;
      }

      final source = findTokenMap(decoded);
      if (source == null) {
        return false;
      }

      final accessToken = (source['access_token'] ??
              source['accessToken'] ??
              source['token'] ??
              source['access'])
          ?.toString()
          .trim();

      final newRefreshToken =
          (source['refresh_token'] ?? source['refreshToken'])
                  ?.toString()
                  .trim() ??
              refreshToken;

      if (accessToken == null || accessToken.isEmpty) {
        return false;
      }

      await TokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: newRefreshToken,
      );

      // The Laravel refresh endpoint rotates the refresh token and currently
      // gives the rotated token a 7-day lifetime. Re-apply the user's
      // Remember Me preference so a remembered session stays remembered.
      if (await TokenStorage.getRememberMe()) {
        try {
          await http.post(
            _buildUri(ApiEndpoints.rememberMe),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode({
              'remember_me': true,
              'refresh_token': newRefreshToken,
            }),
          ).timeout(_timeout);
        } catch (_) {
          // Token refresh itself already succeeded. Do not log the user out
          // only because the optional remember-me extension failed.
        }
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> decodeResponse(
      http.Response response,
      ) {
    final tokenFailure = _tokenFailure(response);
    if (tokenFailure != null) throw UnauthorizedException(tokenFailure);

    Map<String, dynamic> data = {};

    if (response.bodyBytes.isNotEmpty) {
      try {
        final decoded =
        jsonDecode(utf8.decode(response.bodyBytes));

        if (decoded is Map<String, dynamic>) {
          data = decoded;
        }
      } catch (_) {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          throw const ServerException('Invalid response from server.');
        }
      }
    }

    if (response.statusCode >= 200 &&
        response.statusCode < 300) {
      if (data['success'] == false || data['status'] == 'error') {
        throw ApiException((data['message'] ?? 'The operation was not completed.').toString(),
            statusCode: response.statusCode);
      }
      return data;
    }

    final errors = data['errors'];
    String? firstValidationError;
    if (errors is Map) {
      for (final value in errors.values) {
        if (value is List && value.isNotEmpty) {
          firstValidationError = value.first.toString();
          break;
        }
        if (value is String && value.isNotEmpty) {
          firstValidationError = value;
          break;
        }
      }
    }
    final message = firstValidationError ?? (data['message']?.toString().trim().isNotEmpty == true
            ? data['message'].toString()
            : null) ??
        (data['error'] is String ? data['error'] as String : null) ??
        (data['detail'] is String ? data['detail'] as String : null) ??
        (response.statusCode >= 500
            ? 'The service is temporarily unavailable. Please try again.'
            : 'The request could not be completed.');

    if (response.statusCode == 401) {
      throw UnauthorizedException(message);
    }

    if (response.statusCode == 422) {
      throw ValidationException(
        message,
        errors: data['errors'],
      );
    }

    if (response.statusCode >= 400 &&
        response.statusCode < 500) {
      throw ApiException(
        message,
        statusCode: response.statusCode,
      );
    }

    throw ServerException(
      message,
      statusCode: response.statusCode,
    );
  }
}
