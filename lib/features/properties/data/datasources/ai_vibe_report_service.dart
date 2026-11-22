import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

import '../../../../core/errors/exceptions.dart';

/// POST body is taken from the supplied Vibe Report Postman request.
/// No synthetic AI scores are generated when the service is unavailable.
class AiVibeReportService {
  const AiVibeReportService._();
  static final Uri _uri = Uri.parse(
    'https://ai1-j8rp.onrender.com/api/properties/vibe-report',
  );

  static Future<Map<String, dynamic>> report({
    required int propertyId,
    required double latitude,
    required double longitude,
  }) async {
    try {
      final response = await http.post(_uri, headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      }, body: jsonEncode({
        'property_id': propertyId.toString(),
        'latitude': latitude,
        'longitude': longitude,
      })).timeout(const Duration(seconds: 60));
      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw const ServerException('AI service returned an invalid response.');
      }
      if (decoded is! Map) {
        throw const ServerException('AI report response is not an object.');
      }
      final result = decoded.map((key, value) => MapEntry(key.toString(), value));
      if (response.statusCode < 200 || response.statusCode >= 300 || result['success'] == false) {
        throw ServerException(
          (result['message'] ?? result['detail'] ?? 'AI analysis is unavailable right now.').toString(),
          statusCode: response.statusCode,
        );
      }
      return result;
    } on SocketException {
      throw const NetworkException('No internet connection. Please check your network.');
    } on TimeoutException {
      throw const ServerException('AI analysis server did not respond in time.');
    } on http.ClientException catch (error) {
      throw NetworkException(error.message);
    }
  }
}
