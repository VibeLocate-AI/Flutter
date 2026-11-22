import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/nearby_poi_model.dart';

/// Uses the same bundled POI dataset as the map, including each record's icon.
/// No demo POIs or invented locations are added when data is missing.
class NearbyPoiService {
  NearbyPoiService._();
  static final NearbyPoiService instance = NearbyPoiService._();

  static const _assetPath = 'assets/data/dubai_pois.json';
  static const _defaultRadiusKm = 3.0;
  static const _defaultLimit = 12;

  List<NearbyPoiModel>? _cache;
  Future<List<NearbyPoiModel>>? _loading;

  Future<List<NearbyPoiModel>> load() {
    final cached = _cache;
    if (cached != null) return Future.value(cached);
    return _loading ??= _loadFromAsset();
  }

  Future<List<NearbyPoiModel>> _loadFromAsset() async {
    try {
      final raw = await rootBundle.loadString(_assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final parsed = decoded
          .whereType<Map>()
          .map((item) => NearbyPoiModel.fromJson(
                item.map((key, value) => MapEntry(key.toString(), value)),
              ))
          .where((poi) =>
              poi.latitude.isFinite &&
              poi.longitude.isFinite &&
              poi.latitude.abs() <= 90 &&
              poi.longitude.abs() <= 180 &&
              !(poi.latitude == 0 && poi.longitude == 0) &&
              poi.name.isNotEmpty)
          .toList(growable: false);
      _cache = parsed;
      return parsed;
    } catch (_) {
      _loading = null;
      return const [];
    }
  }

  Future<List<NearbyPoiModel>> nearby(
    double latitude,
    double longitude, {
    double radiusKm = _defaultRadiusKm,
    int limit = _defaultLimit,
  }) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        (latitude == 0 && longitude == 0)) {
      return const [];
    }

    final all = await load();
    if (all.isEmpty) return const [];

    final center = LatLng(latitude, longitude);
    final distance = Distance();
    final found = <({NearbyPoiModel poi, double meters})>[];
    for (final poi in all) {
      final meters = distance.as(
        LengthUnit.Meter,
        center,
        LatLng(poi.latitude, poi.longitude),
      );
      if (meters <= radiusKm * 1000) {
        found.add((poi: poi, meters: meters));
      }
    }

    found.sort((a, b) => a.meters.compareTo(b.meters));
    return found.take(limit).map((entry) {
      final poi = entry.poi;
      return NearbyPoiModel(
        id: poi.id,
        name: poi.name,
        nameAr: poi.nameAr,
        category: poi.category,
        subcategory: poi.subcategory,
        latitude: poi.latitude,
        longitude: poi.longitude,
        icon: poi.icon,
        distanceMeters: entry.meters,
      );
    }).toList(growable: false);
  }
}
