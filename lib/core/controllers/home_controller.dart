import 'package:get/get.dart';
import '../../features/home/data/models/ai_search_response_model.dart';
import '../../features/home/data/models/home_model.dart';
import '../../features/home/data/models/property_model.dart';
import '../../features/home/home_dependencies.dart';
import '../../features/properties/properties_dependencies.dart';
import '../errors/exceptions.dart';
import 'property_details_controller.dart';

class HomeController extends GetxController {
  HomeModel? home;
  PropertyModel? highlightedProperty;
  AiSearchResponseModel? aiSearchResponse;
  String? errorMessage;
  String? aiSearchError;
  bool aiSearchOffline = false;
  bool isLoading = false;
  bool isAiSearching = false;
  int? selectedTypeId;

  bool _initialized = false;
  Future<void>? _loadingFuture;
  int _searchGeneration = 0;

  /// Restores the last normalized Home payload without waiting for the network.
  /// The UI calls this before the refresh request so cached cards are visible
  /// immediately after app start.
  Future<void> restoreCached() async {
    if (home != null) return;
    try {
      final cached = await HomeDependencies.getCachedHome();
      if (cached != null) {
        home = cached;
        errorMessage = null;
        isLoading = false;
        _seedPropertyDetailsCache(home);
      }
    } catch (_) {
      // Corrupt/old cache must never block a fresh network request.
    }
  }

  Future<void> initialize({int? highlightPropertyId}) async {
    if (_initialized && highlightPropertyId == null) return;
    await load(
      force: !_initialized,
      highlightPropertyId: highlightPropertyId,
    );
  }

  Future<void> load({
    bool force = false,
    int? highlightPropertyId,
  }) {
    if (_loadingFuture != null && !force) {
      return _loadingFuture!;
    }

    if (_initialized && !force && highlightPropertyId == null) {
      return Future.value();
    }

    final future = _loadInternal(highlightPropertyId);
    _loadingFuture = future;
    return future.whenComplete(() => _loadingFuture = null);
  }

  Future<void> _loadInternal(int? highlightPropertyId) async {
    errorMessage = null;

    // Cache-first: the previous successful Home payload is rendered before
    // waiting for the network. This also means a slow/failing API cannot turn
    // an already usable Home screen into an error screen.
    if (home == null) {
      try {
        home = await HomeDependencies.getCachedHome();
      } catch (_) {}
    }

    isLoading = home == null;

    try {
      final result = await HomeDependencies.getHome();

      // Never replace useful cached data with an empty response. This protects
      // the UI from a temporary Laravel/Render response with no payload.
      if (_hasUsefulData(result) || home == null) {
        home = result;
      }

      PropertyModel? highlighted;
      if (highlightPropertyId != null) {
        try {
          highlighted = await PropertiesDependencies.getPropertyDetails(
            highlightPropertyId,
          );
        } catch (_) {}
      }
      if (highlighted != null) {
        highlightedProperty = highlighted;
      }

      _seedPropertyDetailsCache(home);
      _initialized = true;
      errorMessage = null;
    } on UnauthorizedException {
      // A real authenticated request can still fail after the startup refresh.
      // Keep cached Home visible instead of replacing it with a login/error
      // screen. ApiClient handles its own single refresh attempt.
      if (home != null) {
        errorMessage = null;
        _seedPropertyDetailsCache(home);
      } else {
        errorMessage = 'unauthorized';
      }
      if (home == null) rethrow;
    } catch (e) {
      // If cache exists, silently keep it and refresh again later. Do not show
      // "Unable to load home data" over valid cached content.
      if (home != null) {
        errorMessage = null;
        _seedPropertyDetailsCache(home);
      } else {
        errorMessage = e.toString().replaceFirst('Exception: ', '');
      }
    } finally {
      isLoading = false;
    }
  }

  bool _hasUsefulData(HomeModel model) {
    return model.properties.isNotEmpty ||
        model.featuredProperties.isNotEmpty ||
        model.recommendedProperties.isNotEmpty ||
        model.popularAreas.isNotEmpty ||
        model.topAgents.isNotEmpty;
  }

  void _seedPropertyDetailsCache(HomeModel? value) {
    if (value == null) return;

    final detailsController = Get.isRegistered<PropertyDetailsController>()
        ? Get.find<PropertyDetailsController>()
        : Get.put(PropertyDetailsController(), permanent: true);

    final properties = <PropertyModel>[
      ...value.featuredProperties,
      ...value.recommendedProperties,
      ...value.properties,
    ];

    final seen = <int>{};
    for (final property in properties) {
      if (seen.add(property.id)) {
        detailsController.setProperty(property);
      }
    }

    if (highlightedProperty != null) {
      detailsController.setProperty(highlightedProperty!);
    }
  }

  Future<void> searchAi(String query) async {
    final generation = ++_searchGeneration;
    final q = query.trim();

    if (q.isEmpty) {
      if (generation != _searchGeneration) return;
      aiSearchResponse = null;
      aiSearchError = null;
      aiSearchOffline = false;
      isAiSearching = false;
      return;
    }

    isAiSearching = true;
    aiSearchError = null;
    aiSearchOffline = false;
    aiSearchResponse = null;
    try {
      // Search results and match scores must come from the API. Do not display
      // cached/local substring matches as if they were AI-ranked results.
      final response = await HomeDependencies.aiContextualSearch(q)
          .timeout(const Duration(seconds: 60));
      if (generation != _searchGeneration) return;
      aiSearchResponse = response;
      if (response.properties.isEmpty) {
        aiSearchError = null; // A real empty result is rendered as no results.
      }
    } on NetworkException catch (error) {
      if (generation != _searchGeneration) return;
      aiSearchResponse = null;
      aiSearchOffline = true;
      aiSearchError = error.message;
    } on ApiException catch (error) {
      if (generation != _searchGeneration) return;
      aiSearchResponse = null;
      aiSearchError = error.message;
    } catch (_) {
      if (generation != _searchGeneration) return;
      aiSearchResponse = null;
      aiSearchError = 'Search service is unavailable right now. Please try again.';
    } finally {
      if (generation == _searchGeneration) isAiSearching = false;
    }
  }

  void clearSearch() {
    ++_searchGeneration;
    aiSearchResponse = null;
    aiSearchError = null;
    aiSearchOffline = false;
    isAiSearching = false;
    selectedTypeId = null;
  }

}
