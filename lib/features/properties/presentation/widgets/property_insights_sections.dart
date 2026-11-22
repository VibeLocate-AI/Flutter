import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/app_router.dart';
import '../../../../core/controllers/map_controller_x.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../home/data/models/property_model.dart';
import '../../../map/data/models/map_location_model.dart';
import '../../../map/data/models/nearby_poi_model.dart';
import '../../../map/data/services/nearby_poi_service.dart';
import '../../../map/map_dependencies.dart';
import '../../data/datasources/ai_vibe_report_service.dart';

/// Shows only facts from this property's API details. It intentionally avoids
/// inventing AI match percentages when no verified analysis response exists.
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
  String? _aiError;
  Map<String, dynamic>? _aiReport;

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

  int _completionScore(List<bool> fields) {
    if (fields.isEmpty) return 0;
    return ((fields.where((value) => value).length / fields.length) * 100).round();
  }

  Widget _scoreIndicator(BuildContext context, String label, int? score, Color color) {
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
                    fontWeight: FontWeight.w900, fontSize: 13,
                    color: theme.colorScheme.onSurface, height: 1)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(label, textAlign: TextAlign.center, maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
      ]),
    );
  }

  Future<void> _loadAiReport() async {
    final property = widget.property;
    final lat = property.location?.latitude;
    final lon = property.location?.longitude;
    if (lat == null || lon == null || property.id <= 0 ||
        !lat.isFinite || !lon.isFinite || lat.abs() > 90 ||
        lon.abs() > 180 || (lat == 0 && lon == 0)) {
      setState(() { _aiReport = null; _loadingAi = false;
        _aiError = _ar ? 'لا توجد إحداثيات صالحة لتحليل العقار.' : 'Property coordinates are unavailable for AI analysis.'; });
      return;
    }
    setState(() { _loadingAi = true; _aiError = null; _aiReport = null; });
    try {
      final result = await AiVibeReportService.report(
        propertyId: property.id, latitude: lat, longitude: lon,
      );
      if (!mounted || widget.property.id != property.id) return;
      setState(() { _aiReport = result; _aiError = null; });
    } catch (error) {
      if (!mounted || widget.property.id != property.id) return;
      setState(() { _aiReport = null; _aiError = error.toString(); });
    } finally {
      if (mounted && widget.property.id == property.id) {
        setState(() => _loadingAi = false);
      }
    }
  }

  Map<String, dynamic> get _reportBody {
    dynamic source = _aiReport;
    for (var i = 0; i < 4 && source is Map; i++) {
      final next = source['report'] ?? source['vibe_report'] ??
          source['analysis'] ?? source['data'] ?? source['result'];
      if (next is! Map) break;
      source = next;
    }
    return source is Map
        ? source.map((key, value) => MapEntry(key.toString(), value))
        : const <String, dynamic>{};
  }

  int? _reportedScore(List<String> keys) {
    final source = _reportBody;
    for (final key in keys) {
      dynamic value = source[key];
      if (value is Map) {
        value = value['score'] ?? value['percentage'] ?? value['value'];
      }
      final parsed = value is num ? value.toDouble() :
          double.tryParse(value?.toString() ?? '');
      if (parsed != null && parsed.isFinite && parsed >= 0 && parsed <= 100) {
        return (parsed <= 1 ? parsed * 100 : parsed).round();
      }
    }
    return null;
  }

  String? get _reportNarrative {
    final source = _reportBody;
    for (final key in const ['summary', 'insights', 'recommendation',
      'description', 'analysis_text', 'vibe_summary']) {
      final value = source[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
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
      // The map uses this exact same service/cache, so the amenity records and
      // distance calculations match the map's nearby POI markers.
      pois = await NearbyPoiService.instance.nearby(lat, lon, radiusKm: 3.0, limit: 12);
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
    if (oldWidget.property.id != widget.property.id) {
      _requestedNearby = false;
      _places = const [];
      _nearbyProperties = const [];
      _nearbyError = null;
      _loadingNearby = false;
      _aiReport = null;
      _aiError = null;
      _loadingAi = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) { _loadNearby(); _loadAiReport(); }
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
    // Percentages are displayed only when supplied by the real AI endpoint.
    final lifestyleScore = _reportedScore(const ['lifestyle_score', 'lifestyle', 'lifestyle_match']);
    final investmentScore = _reportedScore(const ['investment_score', 'investment', 'investment_potential']);
    final neighborhoodScore = _reportedScore(const ['neighborhood_score', 'location_score', 'neighborhood', 'location']);
    final overallScore = _reportedScore(const ['overall_score', 'vibe_score', 'score', 'total_score']);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: theme.colorScheme.outlineVariant)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(Icons.auto_awesome, color: primary), const SizedBox(width: 9), Expanded(child: Text(_ar ? 'ملخص وتحليل العقار' : 'Property Insights', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))), Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), decoration: BoxDecoration(color: primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(10)), child: Text(_ar ? 'بيانات حقيقية' : 'Live property data', style: TextStyle(color: primary, fontWeight: FontWeight.w800, fontSize: 11)))]),
          const SizedBox(height: 14),
          if (_loadingAi) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(_ar ? 'جارٍ تحليل العقار بواسطة خدمة AI...' : 'Requesting real AI property analysis...'),
          ] else if (_aiError != null) ...[
            const SizedBox(height: 10),
            Text(_ar ? 'تحليل AI غير متوفر حالياً. بيانات العقار أدناه مأخوذة من السيرفر.'
                : 'AI analysis is unavailable. The property facts below come from the server.'),
            Align(alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(onPressed: _loadAiReport,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_ar ? 'إعادة محاولة التحليل' : 'Retry analysis'))),
          ] else if (_aiReport != null) ...[
            const SizedBox(height: 10),
            Text(_ar ? 'تحليل مباشر من خدمة AI' : 'Live AI service analysis',
              style: theme.textTheme.bodySmall),
            if (_reportNarrative != null) ...[
              const SizedBox(height: 8), Text(_reportNarrative!),
            ],
            if (overallScore != null) ...[
              const SizedBox(height: 8),
              Text('${_ar ? 'التقييم الإجمالي' : 'Overall score'}: $overallScore%',
                style: theme.textTheme.titleMedium),
            ],
          ],
          const SizedBox(height: 14),
          Row(children: [
            _scoreIndicator(context, _ar ? 'نمط المعيشة' : 'Lifestyle', lifestyleScore, const Color(0xFFB86CF5)),
            _scoreIndicator(context, _ar ? 'الاستثمار' : 'Investment', investmentScore, const Color(0xFF35B8F4)),
            _scoreIndicator(context, _ar ? 'الحي والموقع' : 'Neighborhood', neighborhoodScore, const Color(0xFF2CCB98)),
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
