import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/app_router.dart';
import '../../../../core/controllers/map_controller_x.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../home/data/models/property_model.dart';
import '../../../map/data/models/map_location_model.dart';
import '../../../map/data/models/nearby_poi_model.dart';
import '../../../map/map_dependencies.dart';
import 'insights_map_coverage.dart';
import '../../data/datasources/ai_vibe_report_service.dart';

class PropertyInsightsSection extends StatefulWidget {
  const PropertyInsightsSection({super.key, required this.property});
  final PropertyModel property;

  @override
  State<PropertyInsightsSection> createState() => _PropertyInsightsSectionState();
}

class _PropertyInsightsSectionState extends State<PropertyInsightsSection> {
  bool _showReport = true;
  bool _loadingNearby = false;
  String? _nearbyError;
  List<NearbyPoiModel> _places = const [];
  List<_NearbyProperty> _nearbyProperties = const [];
  bool _requestedNearby = false;
  bool _loadingAi = false;
  Object? _aiError;
  Map<String, int>? _aiReport;
  int _aiRequest = 0;
  Map<String, double> _mappedDistances = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadNearby();
        _loadAiReport();
      }
    });
  }

  bool get _ar => LocaleManager.instance.isArabic;
  String _orDash(String? value) => value == null || value.trim().isEmpty ? (_ar ? 'غير متوفر' : 'Not available') : value.trim();
  String _number(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

  Widget _scoreIndicator(BuildContext context, String label, int? score, Color color, {double? meters}) {
    final theme = Theme.of(context);
    final safeScore = score?.clamp(0, 100);
    return Expanded(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 64,
          height: 64,
          child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
            CircularProgressIndicator(
              value: (safeScore ?? 0) / 100,
              strokeWidth: 5.5,
              strokeCap: StrokeCap.round,
              backgroundColor: color.withValues(alpha: .16),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(safeScore == null ? '—' : '$safeScore%', maxLines: 1,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w900, fontSize: 18,
                    color: theme.colorScheme.onSurface, height: 1)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(label, textAlign: TextAlign.center, maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
        if (meters != null)
          Text(
            meters < 1000
                ? '${meters.round()} ${_ar ? 'م' : 'm'}'
                : '${(meters / 1000).toStringAsFixed(1)} ${_ar ? 'كم' : 'km'}',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall,
          ),
        if (safeScore == null && !_loadingAi)
          Text(_ar ? 'بيانات غير كافية' : 'Insufficient data',
            textAlign: TextAlign.center, style: theme.textTheme.labelSmall),
      ]),
    );
  }

  List<String> _reviewTexts(PropertyModel property) {
    return [
      ...property.reviews,
      ...property.reviewItems.map((review) => review.comment),
    ].map((text) => text.trim()).where((text) => text.isNotEmpty).toSet().toList();
  }

  Future<void> _loadAiReport() async {
    final request = ++_aiRequest;
    final property = widget.property;
    final reviews = _reviewTexts(property);
    final mapped = InsightsMapCoverage.forLocation(
      property.location?.latitude,
      property.location?.longitude,
    );
    final coverage = mapped.map((key, place) => MapEntry(key, place.score));
    final distances = mapped.map((key, place) => MapEntry(key, place.meters));
    setState(() {
      _loadingAi = reviews.isNotEmpty;
      _aiError = null;
      _aiReport = coverage;
      _mappedDistances = distances;
    });
    if (reviews.isEmpty) return;

    try {
      final scores = await AiVibeReportService.report(reviews);
      if (!mounted || request != _aiRequest) return;
      setState(() {
        _aiReport = {...coverage, ...scores};
        _mappedDistances = {
          for (final entry in distances.entries)
            if (!scores.containsKey(entry.key)) entry.key: entry.value,
        };
      });
    } catch (error) {
      if (mounted && request == _aiRequest) setState(() => _aiError = error);
    } finally {
      if (mounted && request == _aiRequest) setState(() => _loadingAi = false);
    }
  }

  Future<void> _loadNearby() async {
    if (_loadingNearby) return;
    final location = widget.property.location;
    final lat = location?.latitude;
    final lon = location?.longitude;
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) {
      setState(() {
        _requestedNearby = true;
        _nearbyError = _ar ? 'لا توجد إحداثيات صحيحة لهذا العقار.' : 'This property has no valid map coordinates.';
        _places = const [];
        _nearbyProperties = const [];
      });
      return;
    }

    setState(() { _requestedNearby = true; _loadingNearby = true; _nearbyError = null; });
    List<NearbyPoiModel> pois = const [];
    List<_NearbyProperty> nearbyProperties = const [];
    String? poiError;
    try {
      final response = await ApiClient.get(
        ApiEndpoints.nearbyProperties(widget.property.id),
        authenticated: true,
        queryParameters: {'radius_km': 3},
      );
      final groups = response['nearby'];
      if (groups is Map) {
        pois = groups.values.whereType<List>().expand((items) => items)
            .whereType<Map<String, dynamic>>().map(NearbyPoiModel.fromJson)
            .where((item) => item.displayName.trim().isNotEmpty).toList();
      }
    } catch (_) {
      poiError = _ar ? 'تعذر تحميل الخدمات القريبة الآن.' : 'Nearby amenities could not be loaded right now.';
    }

    // The map also displays properties as markers. Use its same API-backed
    // locations and the same 3 km radius so those visible nearby markers appear
    // in the details screen as well.
    try {
      List<MapLocationModel> locations;
      if (Get.isRegistered<MapControllerX>()) {
        final mapController = Get.find<MapControllerX>();
        if (!mapController.hasLoaded || mapController.locations.isEmpty) {
          await mapController.initialize();
        }
        locations = mapController.locations.toList(growable: false);
      } else {
        // Same data source as the map, even when the map screen was not opened.
        locations = await MapDependencies.getLocations();
      }
      final center = LatLng(lat, lon);
      final distance = Distance();
      nearbyProperties = locations
          .where((item) => (item.propertyId ?? item.id) != widget.property.id &&
              item.latitude.isFinite && item.longitude.isFinite &&
              item.latitude.abs() <= 90 && item.longitude.abs() <= 180 &&
              item.latitude != 0 && item.longitude != 0)
          .map((item) => _NearbyProperty(item,
              distance.as(LengthUnit.Kilometer, center,
                  LatLng(item.latitude, item.longitude)) * 1000))
          .where((item) => item.distanceMeters <= 3000)
          .toList()
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      nearbyProperties = nearbyProperties.take(6).toList(growable: false);
    } catch (_) {
      // Amenity results remain usable if the map controller is not available.
    }

    if (!mounted) return;
    setState(() {
      _places = pois;
      _nearbyProperties = nearbyProperties;
      _nearbyError = (pois.isEmpty && nearbyProperties.isEmpty) ? (poiError ?? (_ar ? 'لم يتم العثور على أماكن مسماة ضمن 3 كم من العقار.' : 'No named places were found within 3 km of this property.')) : null;
    });
    if (poiError != null && (pois.isNotEmpty || nearbyProperties.isNotEmpty)) {
      // Do not show a connection failure when map-backed nearby properties
      // were loaded successfully.
    }
    if (mounted) setState(() => _loadingNearby = false);
  }

  @override
  void didUpdateWidget(covariant PropertyInsightsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.property.id != widget.property.id ||
        oldWidget.property.location?.latitude != widget.property.location?.latitude ||
        oldWidget.property.location?.longitude != widget.property.location?.longitude ||
        !mapEquals(oldWidget.property.vibeReport, widget.property.vibeReport) ||
        !listEquals(_reviewTexts(oldWidget.property), _reviewTexts(widget.property))) {
      _aiRequest++;
      _aiReport = null;
      _aiError = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadAiReport();
      });
    }
    if (oldWidget.property.id != widget.property.id) {
      _requestedNearby = false;
      _places = const [];
      _nearbyProperties = const [];
      _nearbyError = null;
      _loadingNearby = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadNearby();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final property = widget.property;
    final primary = theme.colorScheme.primary;
    final neighborhood = _ar
        ? (property.location?.neighborhoodAr ?? property.location?.neighborhoodName ?? property.location?.neighborhoodEn)
        : (property.location?.neighborhoodEn ?? property.location?.neighborhoodName ?? property.location?.neighborhoodAr);
    final listingType = property.isForRent ? (_ar ? 'للإيجار' : 'For rent') : property.isForSale ? (_ar ? 'للبيع' : 'For sale') : _orDash(property.listingType.isNotEmpty ? property.listingType : property.actionType);
    final condition = _orDash(property.propertyCondition);
    final features = property.features.map((f) => f.displayName).where((s) => s.trim().isNotEmpty).take(4).toList();
    final quietnessScore = _aiReport?['quietness'];
    final safetyScore = _aiReport?['safety'];
    final amenitiesScore = _aiReport?['amenities'];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: theme.colorScheme.outlineVariant)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(Icons.auto_awesome, color: primary), const SizedBox(width: 9), Expanded(child: Text(_ar ? 'ملخص وتحليل العقار' : 'Property Insights', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))), Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), decoration: BoxDecoration(color: primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(10)), child: Text(_ar ? 'بيانات حقيقية' : 'Live property data', style: TextStyle(color: primary, fontWeight: FontWeight.w800, fontSize: 11)))]),
          const SizedBox(height: 14),
          if (_mappedDistances.isNotEmpty)
            Text(_ar
              ? 'مؤشر قرب أقرب مكان مسجّل من كل مجموعة في بيانات خريطة دبي. كلما قرب المكان ارتفعت النسبة. المصدر: © مساهمو OpenStreetMap (ODbL).'
              : 'Proximity to the nearest mapped place in each group in the Dubai map data. Closer places score higher. © OpenStreetMap contributors (ODbL).'),
          if (_loadingAi) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(_ar ? 'جارٍ تحليل العقار بواسطة خدمة AI...' : 'Requesting real AI property analysis...'),
          ] else if (_aiError != null) ...[
            const SizedBox(height: 10),
            Text(switch (_aiError) {
              TimeoutException() => _ar
                  ? 'خدمة التحليل ما ردّت ضمن المهلة. جرّبي مرة ثانية.'
                  : 'The analysis service timed out. Try again.',
              NetworkException() => _ar
                  ? 'تعذّر الاتصال بخدمة التحليل.'
                  : 'Could not connect to the analysis service.',
              _ => _ar
                  ? 'خدمة التحليل لم ترجع درجات لهذا العقار.'
                  : 'The analysis service did not return scores for this property.',
            }),
            Align(alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(onPressed: _loadAiReport,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_ar ? 'إعادة محاولة التحليل' : 'Retry analysis'))),
          ] else if (_aiReport != null && (_aiReport!.isEmpty || _mappedDistances.length < _aiReport!.length)) ...[
            const SizedBox(height: 10),
            Text(
              _aiReport!.isEmpty
                  ? (_ar ? 'لا توجد بيانات مراجعات كافية لحساب النسب.' : 'There is insufficient review data to calculate scores.')
                  : (_ar ? 'تحليل AI لمراجعات العقار الأخيرة' : 'AI analysis of recent property reviews'),
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            _scoreIndicator(context, _mappedDistances.containsKey('quietness')
                ? (_ar ? 'الحدائق وأماكن الاستجمام' : 'Parks & recreation')
                : (_ar ? 'الهدوء' : 'Quietness'), quietnessScore, const Color(0xFFB86CF5), meters: _mappedDistances['quietness']),
            _scoreIndicator(context, _mappedDistances.containsKey('safety')
                ? (_ar ? 'الشرطة والرعاية الصحية' : 'Police & healthcare')
                : (_ar ? 'الأمان' : 'Safety'), safetyScore, const Color(0xFF35B8F4), meters: _mappedDistances['safety']),
            _scoreIndicator(context, _mappedDistances.containsKey('amenities')
                ? (_ar ? 'قرب الخدمات' : 'Nearby amenities')
                : (_ar ? 'الخدمات' : 'Amenities'), amenitiesScore, const Color(0xFF2CCB98), meters: _mappedDistances['amenities']),
          ]),
          const SizedBox(height: 18),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _factCard(context, Icons.weekend_outlined, _ar ? 'نمط المعيشة' : 'Lifestyle', [
              if (property.bedrooms > 0) '${property.bedrooms} ${_ar ? 'غرف نوم' : 'beds'}',
              if (property.bathrooms > 0) '${property.bathrooms} ${_ar ? 'حمامات' : 'baths'}',
              if (property.isFurnished) _ar ? 'مفروش' : 'Furnished',
            ], const Color(0xFFB86CF5))),
            const SizedBox(width: 7),
            Expanded(child: _factCard(context, Icons.account_balance_wallet_outlined, _ar ? 'التكلفة' : 'Investment', [
              if (property.price > 0) '${_number(property.price)} ${property.currency}',
              listingType,
              if (property.areaSqft > 0) '${_number(property.areaSqft)} sqft',
            ], const Color(0xFF35B8F4))),
            const SizedBox(width: 7),
            Expanded(child: _factCard(context, Icons.location_on_outlined, _ar ? 'الموقع' : 'Neighborhood', [
              _orDash(neighborhood),
              _orDash(property.location?.addressLine1),
              condition,
            ], const Color(0xFF2CCB98))),
          ]),
          if (features.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(_ar ? 'مزايا العقار' : 'Property features', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: features.map((feature) => Chip(label: Text(feature), visualDensity: VisualDensity.compact)).toList()),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: () => setState(() => _showReport = !_showReport), icon: Icon(_showReport ? Icons.expand_less : Icons.expand_more), label: Text(_showReport ? (_ar ? 'إخفاء تفاصيل العقار' : 'Hide property facts') : (_ar ? 'عرض تفاصيل العقار' : 'Show property facts'))),
          if (_showReport) Padding(padding: const EdgeInsets.only(top: 8), child: Text([
            '${_ar ? 'العنوان' : 'Title'}: ${property.displayTitle}',
            '${_ar ? 'السعر' : 'Price'}: ${_number(property.price)} ${property.currency}',
            '${_ar ? 'نوع العرض' : 'Listing'}: $listingType',
            '${_ar ? 'حالة الموافقة' : 'Approval'}: ${_approvalLabel(property.normalizedApprovalStatus)}',
            '${_ar ? 'الحي' : 'Neighborhood'}: ${_orDash(neighborhood)}',
            '${_ar ? 'سنة البناء' : 'Year built'}: ${property.yearBuilt?.toString() ?? (_ar ? 'غير متوفر' : 'Not available')}',
            '${_ar ? 'عدد الطوابق' : 'Total floors'}: ${property.totalFloors?.toString() ?? (_ar ? 'غير متوفر' : 'Not available')}',
            '${_ar ? 'رقم الطابق' : 'Floor number'}: ${property.floorNumber?.toString() ?? (_ar ? 'غير متوفر' : 'Not available')}',
            '${_ar ? 'تاريخ التوفر' : 'Availability date'}: ${_orDash(property.availabilityDate)}',
            '${_ar ? 'تاريخ الإعلان' : 'Listing date'}: ${_orDash(property.listingDate)}',
            '${_ar ? 'الحالة' : 'Condition'}: $condition',
            '${_ar ? 'مفروش' : 'Furnished'}: ${property.isFurnished ? (_ar ? 'نعم' : 'Yes') : (_ar ? 'لا / غير محدد' : 'No / unspecified')}',
            '${_ar ? 'عدد المزايا المسجلة' : 'Recorded features'}: ${property.features.length}',
            '${_ar ? 'الإحداثيات' : 'Coordinates'}: ${property.location?.latitude != null && property.location?.longitude != null ? '${property.location!.latitude}, ${property.location!.longitude}' : (_ar ? 'غير متوفرة' : 'Not available')}',
          ].join('\n'), style: theme.textTheme.bodyMedium?.copyWith(height: 1.65))),
        ]),
      ),
      const SizedBox(height: 22),
      Row(children: [const Icon(Icons.map_outlined, color: Color(0xFF008DD2)), const SizedBox(width: 9), Expanded(child: Text(_ar ? 'الأماكن والعقارات القريبة' : 'Nearby Places & Properties', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))), TextButton(onPressed: () => Navigator.of(context).pushNamed(AppRouter.propertyLocation, arguments: property.id), child: Text(_ar ? 'عرض الخريطة' : 'View map'))]),
      const SizedBox(height: 6),
      if (_nearbyError != null && !_loadingNearby) Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(onPressed: _loadNearby, icon: const Icon(Icons.refresh_rounded), label: Text(_ar ? 'إعادة تحميل القريب' : 'Retry nearby items'))),
      if (_loadingNearby) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      if (_nearbyError != null && !_loadingNearby) Padding(padding: const EdgeInsets.all(10), child: Text(_nearbyError!, style: theme.textTheme.bodyMedium)),
      if (_places.isNotEmpty || _nearbyProperties.isNotEmpty) ...[
        const SizedBox(height: 8),
        ..._buildCombinedNearbyItems(context),
      ],
    ]);
  }

  List<Widget> _buildCombinedNearbyItems(BuildContext context) {
    final entries = <_NearbyEntry>[];
    for (final place in _places) {
      entries.add(_NearbyEntry(
        meters: place.distanceMeters ?? double.infinity,
        widget: _nearbyPoiTile(context, place),
      ));
    }
    for (final property in _nearbyProperties) {
      entries.add(_NearbyEntry(
        meters: property.distanceMeters,
        widget: _nearbyPropertyTile(context, property),
      ));
    }
    entries.sort((a, b) => a.meters.compareTo(b.meters));
    return entries.map((entry) => entry.widget).toList(growable: false);
  }

  Widget _factCard(BuildContext context, IconData icon, String title, List<String> values, Color color, {double? width}) {
    final theme = Theme.of(context);
    return SizedBox(width: width, child: Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: color.withValues(alpha: .07), borderRadius: BorderRadius.circular(13), border: Border.all(color: color.withValues(alpha: .22))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: color, size: 19), const SizedBox(height: 5), Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w900)), const SizedBox(height: 5), ...values.map((value) => Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(fontSize: 10.5, height: 1.25))))])));
  }

  String _poiIcon(NearbyPoiModel place) {
    final type = '${place.subcategory} ${place.category} ${place.name}'.toLowerCase();
    if (type.contains('pharmacy') || type.contains('صيدلية') || type.contains('chemist')) return '💊';
    if (type.contains('hospital') || type.contains('clinic') || type.contains('medical') || type.contains('مستشفى') || type.contains('عيادة')) return '🏥';
    if (type.contains('cafe') || type.contains('coffee') || type.contains('مقهى') || type.contains('كوفي')) return '☕';
    if (type.contains('police') || type.contains('شرطة')) return '👮';
    if (type.contains('school') || type.contains('مدرسة')) return '🏫';
    if (type.contains('supermarket') || type.contains('market') || type.contains('grocery') || type.contains('سوبرماركت')) return '🛒';
    if (type.contains('restaurant') || type.contains('مطعم')) return '🍽️';
    if (type.contains('transit') || type.contains('station') || type.contains('metro') || type.contains('محطة')) return '🚉';
    return place.icon.isNotEmpty ? place.icon : '📍';
  }

  Widget _nearbyPoiTile(BuildContext context, NearbyPoiModel place) {
    final theme = Theme.of(context);
    final distance = place.distanceMeters;
    final distanceText = distance == null ? (_ar ? 'المسافة غير متاحة' : 'Distance unavailable') : distance < 1000 ? '${distance.round()} m' : '${(distance / 1000).toStringAsFixed(1)} km';
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(11), decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), border: Border.all(color: theme.colorScheme.outlineVariant)), child: Row(children: [Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: .09), borderRadius: BorderRadius.circular(12)), child: Text(_poiIcon(place), style: const TextStyle(fontSize: 24)),), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(place.displayName, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 2), Text(_ar ? 'مكان قريب · ${place.subcategory.isEmpty ? place.category : place.subcategory}' : 'Nearby place · ${place.subcategory.isEmpty ? place.category : place.subcategory}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))])), const SizedBox(width: 8), Text(distanceText, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w800))]));
  }

  Widget _nearbyPropertyTile(BuildContext context, _NearbyProperty nearby) {
    final theme = Theme.of(context);
    final item = nearby.location;
    final distance = nearby.distanceMeters < 1000 ? '${nearby.distanceMeters.round()} m' : '${(nearby.distanceMeters / 1000).toStringAsFixed(1)} km';
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(11), decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), border: Border.all(color: theme.colorScheme.outlineVariant)), child: Row(children: [Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: .09), borderRadius: BorderRadius.circular(12)), child: Icon(Icons.apartment_rounded, color: theme.colorScheme.primary, size: 23)), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(item.title.isEmpty ? (_ar ? 'عقار قريب' : 'Nearby property') : item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)), Text(_ar ? 'عقار على الخريطة' : 'Property on map', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)), if (item.price.isNotEmpty) Text(item.price, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary))])), const SizedBox(width: 8), Text(distance, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800))]));
  }

  String _approvalLabel(String status) {
    switch (status) {
      case 'approved': return _ar ? 'مقبول' : 'Approved';
      case 'rejected': return _ar ? 'مرفوض' : 'Rejected';
      case 'pending': return _ar ? 'قيد الانتظار' : 'Pending';
      default: return _orDash(status);
    }
  }
}

class _NearbyProperty {
  const _NearbyProperty(this.location, this.distanceMeters);
  final MapLocationModel location;
  final double distanceMeters;
}

class _NearbyEntry {
  const _NearbyEntry({required this.meters, required this.widget});
  final double meters;
  final Widget widget;
}
