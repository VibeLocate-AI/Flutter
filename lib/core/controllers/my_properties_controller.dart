import 'package:get/get.dart';

import '../../features/home/data/models/property_model.dart';
import '../../features/home/presentation/widgets/property_filter_sheet.dart';
import '../../features/properties/properties_dependencies.dart';
import '../errors/exceptions.dart';
import '../storage/token_storage.dart';

class MyPropertiesController extends GetxController {
  final properties = <PropertyModel>[].obs;
  final isLoading = false.obs;
  final error = RxnString();
  final filters = const PropertyFilterValues().obs;
  final selectedTypeId = RxnInt();
  bool hasLoaded = false;
  final offline = false.obs;
  int? _userId;
  int _loadGeneration = 0;

  Future<void> initialize() => reload();

  Future<void> reload() async {
    final generation = ++_loadGeneration;
    final userId = await TokenStorage.getUserId();
    if (generation != _loadGeneration) return;
    if (_userId != userId || userId == null) {
      properties.clear();
      hasLoaded = false;
      _userId = userId;
    }
    isLoading.value = true;
    offline.value = false;
    error.value = null;
    try {
      final result = await PropertiesDependencies.loadMyProperties();
      // The backend alone decides approval_status and which properties exist.
      if (generation != _loadGeneration) return;
      properties.assignAll(result.where((item) => item.id > 0));
      hasLoaded = true;
    } catch (e) {
      if (generation != _loadGeneration) return;
      offline.value = e is NetworkException;
      error.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (generation == _loadGeneration) isLoading.value = false;
    }
  }

  void setFilters(PropertyFilterValues value) => filters.value = value;

  void setTypeId(int? typeId) => selectedTypeId.value = typeId;

  List<PropertyModel> get filtered => properties.where((property) {
        final f = filters.value;
        final typeId = selectedTypeId.value;
        if (typeId != null && property.typeId != typeId) {
          return false;
        }
        if (f.categoryId != null && property.categoryId != f.categoryId) {
          return false;
        }
        if (f.listingType != null) {
          if (f.listingType == 'under_construction' &&
              !property.isUnderConstruction) {
            return false;
          }
          if (f.listingType == 'rent' && !property.isForRent) {
            return false;
          }
          if (f.listingType == 'sale' && !property.isForSale) {
            return false;
          }
        }
        if (f.minPrice != null && property.price < f.minPrice!) return false;
        if (f.maxPrice != null && property.price > f.maxPrice!) return false;
        if (f.minBedrooms != null &&
            property.bedrooms < f.minBedrooms!) {
          return false;
        }
        if (f.minBathrooms != null &&
            property.bathrooms < f.minBathrooms!) {
          return false;
        }
        if (f.minArea != null && property.areaSqft < f.minArea!) return false;
        if (f.maxArea != null && property.areaSqft > f.maxArea!) return false;
        if (f.furnished != null) {
          if (f.furnished == 'furnished' && !property.isFurnished) return false;
          if (f.furnished == 'unfurnished' && property.isFurnished) return false;
        }
        if (f.rentFrequency != null &&
            property.rentFrequency.toLowerCase() !=
                f.rentFrequency!.toLowerCase()) {
          return false;
        }
        if (f.featuredOnly && !property.isFeatured) return false;
        return true;
      }).toList(growable: false);

  void prepend(PropertyModel property) {
    properties.removeWhere((p) => p.id == property.id);
    properties.insert(0, property);
    properties.refresh();
  }
}
