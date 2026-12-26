import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/state/location_manager.dart';
import '../../../../core/storage/home_cache_storage.dart';

abstract class HomeRemoteDataSource {
  Future<Map<String, dynamic>> getHome({void Function(Map<String, dynamic>)? onPartial});
  Future<Map<String, dynamic>?> getCachedHome();
}

class HomeRemoteDataSourceImpl implements HomeRemoteDataSource {
  const HomeRemoteDataSourceImpl();

  @override
  Future<Map<String, dynamic>?> getCachedHome() {
    return HomeCacheStorage.read(_languageCode());
  }

  @override
  Future<Map<String, dynamic>> getHome({void Function(Map<String, dynamic>)? onPartial}) async {
    final language = _languageCode();
    final location = LocationManager.instance;
    final query = <String, dynamic>{'per_page': 100};

    // Never wait for GPS before loading Home. Cached coordinates are used when
    // available; the location manager can refresh them independently.
    if (location.hasCurrentLocation &&
        location.latitude != null &&
        location.longitude != null) {
      query.addAll({
        'sort': 'nearby',
        'latitude': location.latitude,
        'longitude': location.longitude,
      });
    }

    final sections = <String, List<dynamic>>{};
    Object? loadError;

    Map<String, dynamic> snapshot() => {
      'language': language,
      'total': sections['properties']?.length ?? 0,
      ...sections,
      'recommendation_mode': 'recommended',
      'user_location': location.hasCurrentLocation
          ? {'latitude': location.latitude, 'longitude': location.longitude}
          : null,
    };

    Future<void> loadSection(String key, String endpoint, {
      bool authenticated = false,
      Map<String, dynamic>? parameters,
    }) async {
      try {
        final response = await ApiClient.get(
          endpoint,
          authenticated: authenticated,
          queryParameters: parameters,
        );
        final items = switch (key) {
          'properties' || 'featured_properties' || 'recommended_properties' =>
            _uniqueById(_extractPropertyList(response, key: key)),
          _ => _uniqueMaps(_extractListFromResponse(response, key)),
        };
        sections[key] = items;
        if (items.isNotEmpty) onPartial?.call(snapshot());
      } catch (error) {
        loadError ??= error;
      }
    }

    await Future.wait([
      loadSection('properties', ApiEndpoints.propertiesPage(1),
        authenticated: true, parameters: query),
      loadSection('featured_properties', ApiEndpoints.homeFeaturedProperties(language)),
      loadSection('recommended_properties', ApiEndpoints.homeRecommendedProperties(language)),
      loadSection('popular_areas', ApiEndpoints.homePopularAreas(language)),
      loadSection('top_agents', ApiEndpoints.homeTopAgents(language)),
    ]);

    if (sections.values.every((items) => items.isEmpty) && loadError != null) {
      throw loadError!;
    }
    final result = <String, dynamic>{'success': true, 'data': snapshot()};

    // Save exactly the normalized payload consumed by HomeModel. On the next
    // launch the same structure is rendered immediately before the API call.
    try {
      await HomeCacheStorage.save(
        language,
        result['data'] as Map<String, dynamic>,
      );
    } catch (_) {}

    return result;
  }

  Map<String, dynamic>? _extractMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return null;
  }

  List<Map<String, dynamic>> _extractPropertyList(
    Map<String, dynamic> response, {
    String? key,
  }) {
    dynamic value;

    if (key != null && response[key] != null) {
      value = response[key];
    } else if (key != null && response['data'] is Map) {
      final data = _extractMap(response['data']);
      value = data?[key];
    }

    // Important: Laravel may return a direct list in `data` for endpoints
    // such as /featured-properties and /recommended-properties.
    value ??= response['data'];
    value ??= response['items'];
    value ??= response['results'];
    value ??= response['properties'];

    if (value is Map) {
      final map = _extractMap(value);
      value = map?['properties'] ??
          map?['items'] ??
          map?['results'] ??
          map?['data'];
    }

    if (value is! List) return const [];

    return value
        .whereType<Map>()
        .map(
          (item) => item.map(
            (key, value) => MapEntry(key.toString(), value),
          ),
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> _extractListFromResponse(
    Map<String, dynamic> response,
    String key,
  ) {
    dynamic value = response[key];

    if (value == null && response['data'] is Map) {
      value = _extractMap(response['data'])?[key];
    }

    // Endpoints such as /popular-areas and /top-agents can return
    // {data: [...]} directly.
    value ??= response['data'];
    value ??= response['items'];
    value ??= response['results'];

    if (value is Map) {
      final map = _extractMap(value);
      value = map?['items'] ??
          map?['results'] ??
          map?['data'];
    }

    if (value is! List) return const [];

    return value
        .whereType<Map>()
        .map(
          (item) => item.map(
            (key, value) => MapEntry(key.toString(), value),
          ),
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> _uniqueById(
    List<Map<String, dynamic>> items,
  ) {
    final seen = <int>{};
    return items.where((item) {
      final id = _toInt(
        item['id'] ?? item['property_id'] ?? item['user_id'],
      );
      return id == 0 || seen.add(id);
    }).toList(growable: false);
  }

  List<Map<String, dynamic>> _uniqueMaps(
    List<Map<String, dynamic>> items,
  ) {
    final seen = <String>{};
    return items.where((item) {
      final key =
          '${item['id'] ?? ''}|${item['name'] ?? ''}|${item['title'] ?? ''}';
      return seen.add(key);
    }).toList(growable: false);
  }

  int _toInt(dynamic value) =>
      int.tryParse(value?.toString() ?? '') ?? 0;

  String _languageCode() =>
      LocaleManager.instance.isArabic ? 'ar' : 'en';
}
