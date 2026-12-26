import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../../core/errors/exceptions.dart';

class AiVibeReportService {
  const AiVibeReportService._();
  static const _baseUrl = 'https://ai1-j8rp.onrender.com';
  static final _recentAreaScores =
      <
        (int, double, double),
        ({DateTime expiresAt, Map<String, int> scores})
      >{};
  static final _pendingAreaScores =
      <(int, double, double), Future<Map<String, int>>>{};

  static bool hasValidCoordinates(double? lat, double? lon) =>
      lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      (lat != 0 || lon != 0);

  static Future<Map<String, int>> areaPercentages({
    required int propertyId,
    required double latitude,
    required double longitude,
  }) async {
    final key = (propertyId, latitude, longitude);
    final cached = _recentAreaScores[key];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.scores;
    }
    return _pendingAreaScores.putIfAbsent(key, () async {
      try {
        final report = await _request('/api/properties/vibe-report', {
          'property_id': propertyId.toString(),
          'latitude': latitude,
          'longitude': longitude,
        }, timeout: const Duration(seconds: 45));
        final scores = Map<String, int>.unmodifiable(serverPercentages(report));
        if (scores.isNotEmpty) {
          if (_recentAreaScores.length >= 64) {
            _recentAreaScores.remove(_recentAreaScores.keys.first);
          }
          _recentAreaScores[key] = (
            expiresAt: DateTime.now().add(const Duration(minutes: 10)),
            scores: scores,
          );
        }
        return scores;
      } finally {
        _pendingAreaScores.remove(key);
      }
    });
  }

  static Map<String, int> serverPercentages(Map<String, dynamic>? report) {
    if (report == null ||
        report['data_confidence'] != 'sufficient' ||
        (int.tryParse(report['reviews_analyzed'].toString()) ?? 0) < 3) {
      return const {};
    }
    final percentages = <String, int>{};
    for (final key in ['quietness', 'safety', 'amenities']) {
      final score = double.tryParse(report['${key}_score'].toString());
      if (score != null && score.isFinite && score >= 0 && score <= 10) {
        percentages[key] = (score * 10).round();
      }
    }
    return percentages;
  }

  static Future<Map<String, int>> report(List<String> reviews) async {
    const dimensions = ['quietness', 'safety', 'amenities'];
    final results = await Future.wait(
      reviews.take(5).map((review) async {
        try {
          return (analysis: await _analyze(review), error: null);
        } catch (error) {
          return (analysis: null, error: error);
        }
      }),
    );
    final analyses = results
        .map((result) => result.analysis)
        .whereType<Map<String, dynamic>>()
        .toList();
    if (analyses.isEmpty && results.isNotEmpty) throw results.first.error!;
    final percentages = <String, int>{};
    for (final dimension in dimensions) {
      final scores = analyses
          .where((analysis) => analysis['${dimension}_mentioned'] == true)
          .map((analysis) => analysis['sentiment_score'])
          .whereType<num>()
          .where((score) => score.isFinite && score >= -1 && score <= 1)
          .toList();
      if (scores.isEmpty) continue;
      final mean = scores.reduce((sum, score) => sum + score) / scores.length;
      percentages[dimension] = ((mean + 1) * 50).round();
    }
    return percentages;
  }

  static Future<Map<String, dynamic>> _analyze(String review) => _request(
    '/api/reviews/analyze',
    {'text': review, 'source': 'property_review'},
  );

  static Future<Map<String, dynamic>> _request(
    String path,
    Map<String, Object> payload, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse(_baseUrl + path),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw const ServerException('AI service returned an invalid response.');
      }
      if (decoded is! Map) {
        throw const ServerException('AI report response is not an object.');
      }
      final result = decoded.map(
        (key, value) => MapEntry(key.toString(), value),
      );
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          result['success'] == false) {
        throw ServerException(
          (result['message'] ??
                  result['detail'] ??
                  'AI analysis is unavailable right now.')
              .toString(),
          statusCode: response.statusCode,
        );
      }
      return result;
    } on SocketException {
      throw const NetworkException(
        'No internet connection. Please check your network.',
      );
    } on http.ClientException catch (error) {
      throw NetworkException(error.message);
    }
  }
}
