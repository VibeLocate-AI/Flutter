import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../models/agent_property.dart';

typedef AgentPage<T> = ({List<T> items, int? total, bool hasMore});

class AgentRemoteDataSource {
  Future<AgentPage<AgentProperty>> getProperties(
    String status, {
    int page = 1,
  }) async {
    final result = await _getPage(
      ApiEndpoints.agentProperties,
      ['data', 'properties', 'items', 'results'],
      page: page,
      query: {'status': status},
    );
    return (
      items: result.items
          .map(AgentProperty.fromJson)
          .where((item) => item.id > 0)
          .toList(),
      total: result.total,
      hasMore: result.hasMore,
    );
  }

  Future<AgentPage<Map<String, dynamic>>> getPois({int page = 1}) => _getPage(
    ApiEndpoints.agentPois,
    ['data', 'pois', 'items', 'results'],
    page: page,
  );

  Future<void> createPoi(Map<String, dynamic> body) async {
    await ApiClient.post(
      ApiEndpoints.agentPois,
      authenticated: true,
      body: body,
    );
  }

  Future<void> updatePoi(int id, Map<String, dynamic> body) async {
    await ApiClient.put(
      '${ApiEndpoints.agentPois}/$id',
      authenticated: true,
      body: body,
    );
  }

  Future<void> deletePoi(int id) async {
    await ApiClient.delete(
      '${ApiEndpoints.agentPois}/$id',
      authenticated: true,
    );
  }

  Future<void> approveProperty(int id) async {
    await ApiClient.put(
      '${ApiEndpoints.agentProperties}/$id/approve',
      authenticated: true,
    );
  }

  Future<void> rejectProperty(int id, {String? reason}) async {
    await ApiClient.put(
      '${ApiEndpoints.agentProperties}/$id/reject',
      authenticated: true,
      body: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
  }

  Future<AgentPage<Map<String, dynamic>>> _getPage(
    String path,
    List<String> keys, {
    required int page,
    Map<String, dynamic> query = const {},
  }) async {
    final response = await ApiClient.get(
      path,
      queryParameters: {...query, 'page': page, 'per_page': 20},
      authenticated: true,
    );
    final items = _findFirstList(response, keys)
        .whereType<Map>()
        .map(
          (item) => item.map((key, value) => MapEntry(key.toString(), value)),
        )
        .toList();
    final pagination = response['pagination'];
    final total = pagination is Map
        ? int.tryParse('${pagination['total']}')
        : null;
    final lastPage = pagination is Map
        ? int.tryParse('${pagination['last_page']}')
        : null;
    return (
      items: items,
      total: total,
      hasMore: items.isNotEmpty && page < (lastPage ?? page),
    );
  }

  /// Finds a list through the common Laravel envelopes without dropping
  /// nested response data. If a future backend response adds another wrapper,
  /// the recursive fallback still finds the first list.
  List<dynamic> _findFirstList(dynamic value, List<String> preferredKeys) {
    if (value is List) return value;
    if (value is! Map) return const [];

    final map = value.map((key, value) => MapEntry(key.toString(), value));

    for (final key in preferredKeys) {
      final candidate = map[key];
      if (candidate is List) return candidate;
      final nested = _findFirstList(candidate, preferredKeys);
      if (nested.isNotEmpty) return nested;
    }

    for (final entry in map.entries) {
      final nested = _findFirstList(entry.value, preferredKeys);
      if (nested.isNotEmpty) return nested;
    }

    return const [];
  }
}
