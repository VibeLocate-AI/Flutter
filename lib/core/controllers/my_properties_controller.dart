import 'package:get/get.dart';

import '../../features/home/data/models/property_model.dart';
import '../../features/home/presentation/widgets/property_filter_sheet.dart';
import '../../features/properties/properties_dependencies.dart';
import '../storage/my_properties_storage.dart';

class MyPropertiesController extends GetxController {
  final properties = <PropertyModel>[].obs;
  final isLoading = false.obs;
  final error = RxnString();
  final filters = const PropertyFilterValues().obs;
  final selectedTypeId = RxnInt();
  bool hasLoaded = false;

  Future<void> initialize() => reload();

  Future<void> reload() async {
    isLoading.value = true;
    error.value = null;
    try {
      final result = await PropertiesDependencies.loadMyProperties();
      // The backend alone decides approval_status and which properties exist.
      properties.assignAll(result.where((item) => item.id > 0));
      hasLoaded = true;
    } catch (e) {
      properties.clear();
      error.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isLoading.value = false;
    }
  }

  Map<String, dynamic> _propertyToCache(PropertyModel property) {
    final map = <String, dynamic>{
      'id': property.id,
      'type_id': property.typeId,
      'category_id': property.categoryId,
      'status_id': property.statusId,
      'approval_status': property.approvalStatus,
      'local_pending_sync': property.localPendingSync,
      'is_featured': property.isFeatured,
      'title': property.title,
      'slug': property.slug,
      'description': property.description,
      'title_en': property.titleEn,
      'title_ar': property.titleAr,
      'description_en': property.descriptionEn,
      'description_ar': property.descriptionAr,
      'price': property.price,
      'currency': property.currency,
      'rent_frequency': property.rentFrequency,
      'area_sqft': property.areaSqft,
      'bedrooms': property.bedrooms,
      'bathrooms': property.bathrooms,
      'is_furnished': property.isFurnished,
      'property_condition': property.propertyCondition,
      'listing_type': property.listingType,
      'action_type': property.actionType,
      'virtual_tour_url': property.virtualTourUrl,
      'floor_number': property.floorNumber,
      'total_floors': property.totalFloors,
      'year_built': property.yearBuilt,
      'availability_date': property.availabilityDate,
      'listing_date': property.listingDate,
      'is_favorite': property.isFavorite,
    };

    if (property.owner != null) map['owner'] = property.owner;
    if (property.agency != null) map['agency'] = property.agency;

    if (property.location != null) {
      map['location'] = {
        'id': property.location!.id,
        'property_id': property.location!.propertyId,
        'address_line_1': property.location!.addressLine1,
        'address_line_2': property.location!.addressLine2,
        'building_name': property.location!.buildingName,
        'latitude': property.location!.latitude,
        'longitude': property.location!.longitude,
        'neighborhood_id': property.location!.neighborhoodId,
        'street_id': property.location!.streetId,
        'neighborhood_name': property.location!.neighborhoodName,
        'neighborhood_en': property.location!.neighborhoodEn,
        'neighborhood_ar': property.location!.neighborhoodAr,
      };
    }

    if (property.primaryImage != null) {
      map['primary_image'] = {
        'id': property.primaryImage!.id,
        'property_id': property.primaryImage!.propertyId,
        'image_url': property.primaryImage!.imageUrl,
        'is_primary': property.primaryImage!.isPrimary,
        'display_order': property.primaryImage!.displayOrder,
      };
    }

    map['images'] = property.images
        .map(
          (image) => {
            'id': image.id,
            'property_id': image.propertyId,
            'image_url': image.imageUrl,
            'is_primary': image.isPrimary,
            'display_order': image.displayOrder,
          },
        )
        .toList();

    return map;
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
