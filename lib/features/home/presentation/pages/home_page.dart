import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../core/controllers/home_controller.dart';
import '../../../../core/controllers/property_details_controller.dart';

import '../../../../core/localization/localization.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../app/app_router.dart';
import '../../../../core/widgets/no_internet_view.dart';
import '../../../../core/widgets/no_results_view.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/state/location_manager.dart';
import '../../../../core/location/location_service.dart';
import '../../data/models/home_model.dart';
import '../../data/models/ai_search_response_model.dart';
import '../../data/models/property_model.dart';
import '../../../properties/presentation/pages/all_properties_page.dart';
import '../../../properties/properties_dependencies.dart';
import '../../../notifications/presentation/pages/notifications_page.dart';
import '../widgets/featured_property_card.dart';
import '../widgets/home_error_view.dart';
import '../widgets/home_header.dart';
import '../widgets/home_loading_view.dart';
import '../widgets/home_search_bar.dart';
import '../widgets/popular_area_card.dart';
import '../widgets/property_categories.dart';
import '../widgets/property_filter_sheet.dart';
import '../widgets/property_section_header.dart';
import '../widgets/recommended_property_card.dart';
import '../widgets/top_agent_card.dart';
import '../../../agent/presentation/pages/agent_details_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.highlightPropertyId,
  });

  final int? highlightPropertyId;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController =
  TextEditingController();

  HomeModel? _home;

  String? _errorMessage;

  bool _isLoading = true;

  int? _selectedTypeId;
  PropertyPurchaseTab? _purchaseTab;
  final _catalogs = <(PropertyPurchaseTab, int?), _CatalogPageState>{};


  String _searchQuery = '';
  bool _searchSubmitted = false;

  bool _isAiSearching = false;
  String? _aiSearchError;
  bool _aiSearchOffline = false;

  AiSearchResponseModel? _aiSearchResponse;
  PropertyModel? _highlightedProperty;

  PropertyFilterValues _filterValues =
  const PropertyFilterValues();

  @override
  void initState() {
    super.initState();
    LocaleManager.instance.addListener(_onLocaleChanged);
    _loadHome(force: true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final manager = LocationManager.instance;
      if (manager.isUpdating) return;
      final changed = await manager.updateCurrentLocation();
      if (changed && mounted) {
        // The first Home payload is shown immediately. Once GPS resolves,
        // refresh once so nearby/recommended data uses the real location.
        await _loadHome(force: true);
      }
    });
  }

  void _onLocaleChanged() {
    if (!mounted) return;
    _clearSearch();
    _loadHome(force: true);
  }

  @override
  void dispose() {
    LocaleManager.instance.removeListener(_onLocaleChanged);
    Get.find<HomeController>().clearSearch();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHome({bool force = true}) async {
    final controller = Get.find<HomeController>();

    // IMPORTANT: paint the cache first. Do not wait for Render/Laravel before
    // the first setState; otherwise the app still looks like a blank/error
    // screen even though a valid cached Home payload exists.
    await controller.restoreCached();
    if (mounted) {
      setState(() {
        _home = controller.home;
        _highlightedProperty = controller.highlightedProperty;
        _errorMessage = controller.errorMessage;
      });
    }

    void paintPartial() {
      if (mounted) setState(() => _home = controller.home);
    }

    try {
      if (force) {
        await controller.load(
          force: true,
          highlightPropertyId: widget.highlightPropertyId,
          onPartial: paintPartial,
        );
      } else {
        await controller.initialize(
          highlightPropertyId: widget.highlightPropertyId,
          onPartial: paintPartial,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _home = controller.home;
          _highlightedProperty = controller.highlightedProperty;
          _errorMessage = controller.errorMessage;
          _aiSearchResponse = controller.aiSearchResponse;
          _aiSearchError = controller.aiSearchError;
          _aiSearchOffline = controller.aiSearchOffline;
          _isAiSearching = controller.isAiSearching;
        });
      }
    }
  }

  void _onCategorySelected(int? typeId) {
    final searching = _searchQuery.trim().isNotEmpty;
    setState(() {
      _selectedTypeId = typeId;
      if (typeId == null) _purchaseTab = null;
      // When the user is already searching, category chips are filters for
      // that search. Do not erase the query or its results.
      if (!searching) {
        _aiSearchResponse = null;
        _aiSearchError = null;
        _searchController.clear();
        _isAiSearching = false;
      }
    });
    final tab = _purchaseTab;
    if (tab != null && (_catalogs[(tab, typeId)]?.nextPage ?? 1) == 1) {
      _loadCatalogPage(tab);
    }
  }

  void _selectPurchaseTab(PropertyPurchaseTab tab) {
    setState(() {
      _purchaseTab = tab;
      _filterValues = _filterValues.copyWith(
        clearListingType: true,
        clearRentFrequency: true,
        clearCategoryId: true,
      );
    });
    if ((_catalogs[(tab, _selectedTypeId)]?.nextPage ?? 1) == 1) _loadCatalogPage(tab);
  }

  Future<void> _loadCatalogPage(PropertyPurchaseTab tab, {bool refresh = false}) async {
    final typeId = _selectedTypeId;
    final catalog = _catalogs.putIfAbsent((tab, typeId), _CatalogPageState.new);
    if (catalog.loading || (!catalog.hasMore && !refresh)) return;
    final page = refresh ? 1 : catalog.nextPage;
    setState(() {
      catalog.loading = true;
      catalog.failed = false;
    });
    try {
      final result = await PropertiesDependencies.loadCatalogPage(
        page, categoryId: tab.categoryId, typeId: typeId,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) catalog.items.clear();
        for (final property in result.items) {
          catalog.items[property.id] = property;
        }
        catalog.nextPage = page + 1;
        catalog.hasMore = result.hasMore;
        catalog.loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        catalog.loading = false;
        catalog.failed = true;
      });
    }
  }

  Widget _buildPurchaseListings(AppLocalization localization) {
    final ar = localization.locale.languageCode == 'ar';
    final tab = _purchaseTab!;
    final catalog = _catalogs[(tab, _selectedTypeId)]!;
    final listings = _filterProperties(catalog.items.values.where((property) {
      return switch (tab) {
        PropertyPurchaseTab.sell => property.matchesSellTab,
        PropertyPurchaseTab.rent => property.isForRent,
      };
    }).toList());
    final Widget footer;
    if (catalog.loading) {
      footer = const Center(child: CircularProgressIndicator());
    } else if (catalog.failed || catalog.hasMore) {
      footer = Center(child: OutlinedButton(
        onPressed: () => _loadCatalogPage(tab, refresh: !catalog.hasMore),
        child: Text(catalog.failed
            ? (ar ? 'تعذّر تحميل العقارات. حاول مجددًا' : 'Could not load listings. Retry')
            : (ar ? 'تحميل المزيد' : 'Load more listings')),
      ));
    } else {
      footer = listings.isEmpty
          ? Center(child: Text(localization.translate('no_properties')))
          : const SizedBox.shrink();
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
      sliver: SliverList.separated(
        itemCount: listings.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          if (index == listings.length) return footer;
          final property = listings[index];
          return RecommendedPropertyCard(
            property: property,
            variant: PropertyCardVariant.nearby,
            onTap: () => _openProperty(property),
          );
        },
      ),
    );
  }

  Future<void> _showFilters() async {
    final currentValues = _filterValues;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor:
      Theme.of(context).colorScheme.surface,
      builder: (context) {
        return SizedBox(
          height:
          MediaQuery.sizeOf(context).height * 0.90,
          child: PropertyFilterSheet(
            initialValues: currentValues,
            onApply: (values) {
              final tab = switch ((values.categoryId, values.listingType, values.rentFrequency)) {
                (5, _, _) || (_, 'rent', _) => PropertyPurchaseTab.rent,
                (4, _, _) || (_, 'sale', _) => PropertyPurchaseTab.sell,
                (_, _, String _) => PropertyPurchaseTab.rent,
                _ => null,
              };
              setState(() {
                _filterValues = values;
                _purchaseTab = tab ?? _purchaseTab;
              });
              if (tab != null && (_catalogs[(tab, _selectedTypeId)]?.nextPage ?? 1) == 1) {
                _loadCatalogPage(tab);
              }
            },
          ),
        );
      },
    );
  }

  void _onSearchChanged(String value) {
    final query = value.trim();
    if (_searchQuery == query) return;
    Get.find<HomeController>().clearSearch();
    setState(() {
      _searchQuery = query;
      _searchSubmitted = false;
      _aiSearchResponse = null;
      _aiSearchError = null;
      _aiSearchOffline = false;
      _isAiSearching = false;
    });
  }

  Future<void> _performAiSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    FocusManager.instance.primaryFocus?.unfocus();
    final controller = Get.find<HomeController>();
    setState(() {
      _searchQuery = query;
      _searchSubmitted = true;
      _isAiSearching = true;
      _aiSearchError = null;
    });
    final searchFuture = controller.searchAi(query);
    setState(() {
      _aiSearchResponse = controller.aiSearchResponse;
      _aiSearchError = controller.aiSearchError;
      _aiSearchOffline = controller.aiSearchOffline;
      _isAiSearching = controller.isAiSearching;
    });
    await searchFuture;
    if (!mounted) return;
    setState(() {
      _aiSearchResponse = controller.aiSearchResponse;
      _aiSearchError = controller.aiSearchError;
      _aiSearchOffline = controller.aiSearchOffline;
      _isAiSearching = controller.isAiSearching;
    });
  }

  void _openProperty(PropertyModel property) {
    Get.find<PropertyDetailsController>().seedProperty(property);
    Navigator.pushNamed(
      context,
      AppRouter.propertyDetails,
      arguments: property.id,
    );
  }


  void _clearSearch() {
    FocusManager.instance.primaryFocus?.unfocus();
    Get.find<HomeController>().clearSearch();
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _searchSubmitted = false;
      _selectedTypeId = null;
      _purchaseTab = null;
      _filterValues = const PropertyFilterValues();
      _aiSearchResponse = null;
      _aiSearchError = null;
      _isAiSearching = false;
    });
  }

  List<PropertyModel> _filterProperties(
      List<PropertyModel> properties, {
        bool applySearchText = true,
      }) {
    return properties.where((property) {
      final matchesType =
              _selectedTypeId == null ||
              property.typeId == _selectedTypeId;

      if (!matchesType) {
        return false;
      }

      final filter = _filterValues;

      if (filter.categoryId != null &&
          property.categoryId != filter.categoryId) {
        return false;
      }

      if (filter.listingType != null) {
        final matchesListing = switch (filter.listingType) {
          'rent' => property.isForRent,
          'sale' => property.isForSale,
          'under_construction' => property.isUnderConstruction,
          _ => true,
        };
        if (!matchesListing) return false;
      }

      if (filter.minPrice != null &&
          property.price < filter.minPrice!) {
        return false;
      }

      if (filter.maxPrice != null &&
          property.price > filter.maxPrice!) {
        return false;
      }

      if (filter.minBedrooms != null &&
          property.bedrooms < filter.minBedrooms!) {
        return false;
      }

      if (filter.minBathrooms != null &&
          property.bathrooms < filter.minBathrooms!) {
        return false;
      }

      if (filter.minArea != null &&
          property.areaSqft < filter.minArea!) {
        return false;
      }

      if (filter.maxArea != null &&
          property.areaSqft > filter.maxArea!) {
        return false;
      }

      if (filter.furnished != null) {
        final wanted =
            filter.furnished!.toLowerCase();
        final actual =
            property.isFurnished
                ? 'furnished'
                : 'unfurnished';

        if (wanted != actual) {
          return false;
        }
      }

      if (filter.rentFrequency != null &&
          property.rentFrequency !=
              filter.rentFrequency) {
        return false;
      }

      if (filter.featuredOnly &&
          !property.isFeatured) {
        return false;
      }

      if (!applySearchText || _searchQuery.isEmpty) {
        return true;
      }

      final query = _searchQuery.toLowerCase();

      final title = property.displayTitle.toLowerCase();

      final description = property.displayDescription.toLowerCase();

      final location =
          property.location?.addressLine1 ?? '';

      final normalizedLocation =
      location.toLowerCase();

      final slug =
      property.slug.toLowerCase();

      return title.contains(query) ||
          description.contains(query) ||
          normalizedLocation.contains(query) ||
          slug.contains(query);
    }).toList();
  }

  List<PropertyModel> _featuredProperties(
      HomeModel home,
      ) {
    final source = <PropertyModel>[
      ...(_highlightedProperty == null
          ? const <PropertyModel>[]
          : <PropertyModel>[_highlightedProperty!]),
      ...home.featuredProperties,
    ];
    return _filterProperties(_uniqueProperties(source));
  }

  List<PropertyModel> _recommendedProperties(
      HomeModel home,
      ) {
    final source = <PropertyModel>[
      ...(_highlightedProperty == null
          ? const <PropertyModel>[]
          : <PropertyModel>[_highlightedProperty!]),
      ...home.recommendedProperties,
    ];
    return _filterProperties(_uniqueProperties(source));
  }

  List<PropertyModel> _nearbyProperties(
      HomeModel home,
      ) {
    final source = home.properties.isNotEmpty
        ? home.properties
        : home.recommendedProperties;

    return _filterProperties(_uniqueProperties([
      ...(_highlightedProperty == null
          ? const <PropertyModel>[]
          : <PropertyModel>[_highlightedProperty!]),
      ...source,
    ]));
  }

  List<PropertyModel> _rentProperties(HomeModel home) {
    return _filterProperties(
      _uniqueProperties(home.properties.where((p) => p.isForRent).toList()),
    );
  }

  List<PropertyModel> _saleProperties(HomeModel home) {
    return _filterProperties(
      _uniqueProperties(home.properties.where((p) => p.isForSale).toList()),
    );
  }

  List<PropertyModel> _underConstructionProperties(HomeModel home) {
    return _filterProperties(
      _uniqueProperties(
        home.properties.where((p) => p.isUnderConstruction).toList(),
      ),
    );
  }

  List<PropertyModel> _uniqueProperties(List<PropertyModel> properties) {
    final seen = <int>{};
    return properties.where((property) => seen.add(property.id)).toList();
  }

  Future<void> _showNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NotificationsPage(),
      ),
    );
  }

  Future<void> _showLocation() async {
    final localization = AppLocalization.of(context);

    final result = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) {
        return AnimatedBuilder(
          animation: LocationManager.instance,
          builder: (context, _) {
            final manager = LocationManager.instance;
            final current = manager.displayLocation;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 42,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      localization.translate('current_location'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      current.isEmpty
                          ? localization.translate('location_unavailable')
                          : current,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: manager.isUpdating
                            ? null
                            : () async {
                                final success =
                                    await manager.updateCurrentLocation();
                                if (context.mounted) {
                                  Navigator.pop(context, success);
                                }
                              },
                        icon: manager.isUpdating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location_rounded),
                        label: Text(
                          manager.isUpdating
                              ? localization.translate('updating_location')
                              : localization.translate('use_current_location'),
                        ),
                      ),
                    ),
                    if (current.isEmpty && !manager.isUpdating) ...[
                      const SizedBox(height: 10),
                      Text(
                        localization.translate('location_permission_hint'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: LocationService.instance.openLocationSettings,
                              icon: const Icon(Icons.location_on_outlined),
                              label: Text(
                                localization.translate('open_location_settings'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: LocationService.instance.openAppSettings,
                              icon: const Icon(Icons.settings_outlined),
                              label: Text(
                                localization.translate('open_app_settings'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (result == true && mounted) {
      await _loadHome(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<HomeController>();
    _home = controller.home ?? _home;
    _highlightedProperty = controller.highlightedProperty ?? _highlightedProperty;
    _errorMessage = controller.errorMessage;
    _aiSearchResponse = controller.aiSearchResponse ?? _aiSearchResponse;
    _aiSearchError = controller.aiSearchError;
    _aiSearchOffline = controller.aiSearchOffline;
    _isAiSearching = controller.isAiSearching;
    _isLoading = controller.isLoading && _home == null;
    return Scaffold(
      backgroundColor:
      Theme.of(context)
          .scaffoldBackgroundColor,
      body: SafeArea(
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final controller = Get.find<HomeController>();
    if (_home == null && controller.home != null) {
      _home = controller.home;
      _highlightedProperty = controller.highlightedProperty;
      _errorMessage = controller.errorMessage;
    }
    _isLoading = controller.isLoading && _home == null;
    if (_home != null && controller.home != null &&
        identical(_home, controller.home) == false) {
      _home = controller.home;
    }
    _highlightedProperty ??= controller.highlightedProperty;

    if (_isLoading) {
      return const HomeLoadingView();
    }

    if (_errorMessage != null) {
      return controller.offline
          ? NoInternetView(onRetry: _loadHome)
          : HomeErrorView(
              message: _errorMessage!,
              onRetry: _loadHome,
            );
    }

    if (_home == null) {
      return HomeErrorView(
        message:
        AppLocalization.of(context).translate(
          'home_load_error',
        ),
        onRetry: _loadHome,
      );
    }

    return _buildHomeContent(
      context,
      _home!,
    );
  }

  Widget _buildHomeContent(
      BuildContext context,
      HomeModel home,
      ) {
    final localization =
    AppLocalization.of(context);

    final featured =
    _featuredProperties(home);

    final recommended =
    _recommendedProperties(home);

    final nearby =
    _nearbyProperties(home);
    final allProperties = _filterProperties(
      _uniqueProperties(home.properties),
    );
    final rentProperties = _rentProperties(home);
    final saleProperties = _saleProperties(home);
    final underConstructionProperties =
        _underConstructionProperties(home);

    final isSearchMode =
        _searchQuery.isNotEmpty;
    final screenWidth = Responsive.width(context);
    final featuredHeight = screenWidth < 360
        ? 340.0
        : screenWidth < 420
            ? 355.0
            : 365.0;

    return RefreshIndicator(
      onRefresh: () async {
        if (_purchaseTab != null) {
          await _loadCatalogPage(_purchaseTab!, refresh: true);
        } else {
          await _loadHome();
        }
      },
      child: CustomScrollView(
        physics:
        const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              20,
              14,
              20,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: HomeHeader(
                onLocationTap: _showLocation,
                onNotificationsTap:
                _showNotifications,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              16,
              10,
              16,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: HomeSearchBar(
                controller:
                _searchController,
                onChanged:
                _onSearchChanged,
                onSubmitted: (_) {
                  _performAiSearch();
                },
                onSearch:
                _performAiSearch,
                isSearching: _searchSubmitted,
                onCancel: _clearSearch,
              ),
            ),
          ),
          // Category and property type filters are hidden in AI search mode.
          if (!isSearchMode) SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            sliver: SliverToBoxAdapter(
              child: PropertyCategories(
                onCategorySelected: _onCategorySelected,
                onMoreFilters: _showFilters,
                purchaseTab: _purchaseTab,
                onPurchaseTabSelected: _selectPurchaseTab,
              ),
            ),
          ),
          if (isSearchMode)
            ..._buildSearchResults(
              context,
              localization,
            )
          else if (_purchaseTab != null)
            _buildPurchaseListings(localization)
          else ...[
            if (home.popularAreas.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  28,
                  0,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child:
                  PropertySectionHeader(
                    titleKey:
                    'popular_areas',
                    subtitleKey: 'popular_areas_subtitle',
                  ),
                ),
              ),
            if (home.popularAreas.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.only(
                  top: 14,
                  bottom: 2,
                ),
                sliver: SliverToBoxAdapter(
                  child: SizedBox(
                    height: 128,
                    child: ListView.separated(
                      padding:
                      const EdgeInsets
                          .symmetric(
                        horizontal: 20,
                      ),
                      scrollDirection:
                      Axis.horizontal,
                      physics:
                      const BouncingScrollPhysics(),
                      itemCount:
                      home.popularAreas.length,
                      separatorBuilder:
                          (_, _) {
                        return const SizedBox(
                          width: 12,
                        );
                      },
                      itemBuilder:
                          (context, index) {
                        return PopularAreaCard(
                          area:
                          home.popularAreas[
                          index],
                        );
                      },
                    ),
                  ),
                ),
              ),
            if (featured.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  28,
                  20,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child:
                  PropertySectionHeader(
                    titleKey:
                    'featured_properties',
                    subtitleKey: 'featured_subtitle',
                    onSeeAll: () {
                      _showAllProperties(
                        context,
                        featured,
                        titleKey: 'featured_properties',
                        subtitleKey: 'featured_subtitle',
                      );
                    },
                  ),
                ),
              ),
            if (featured.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.only(
                  top: 14,
                  bottom: 2,
                ),
                sliver: SliverToBoxAdapter(
                  child: SizedBox(
                    height: featuredHeight,
                    child: ListView.separated(
                      padding:
                      const EdgeInsets
                          .symmetric(
                        horizontal: 20,
                      ),
                      scrollDirection:
                      Axis.horizontal,
                      physics:
                      const BouncingScrollPhysics(),
                      itemCount:
                      featured.length,
                      separatorBuilder:
                          (_, _) {
                        return const SizedBox(
                          width: 14,
                        );
                      },
                      itemBuilder:
                          (context, index) {
                        return FeaturedPropertyCard(
                          property: featured[index],
                          onTap: () => _openProperty(featured[index]),
                        );
                      },
                    ),
                  ),
                ),
              ),
            if (recommended.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  28,
                  20,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child:
                  PropertySectionHeader(
                    titleKey:
                    'recommended_property',
                    subtitleKey: 'recommended_subtitle',
                    onSeeAll: () {
                      _showAllProperties(
                        context,
                        recommended,
                        titleKey: 'recommended_property',
                        subtitleKey: 'recommended_subtitle',
                      );
                    },
                  ),
                ),
              ),
            if (recommended.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children:
                    recommended
                        .map(
                          (property) {
                        return Padding(
                          padding:
                          const EdgeInsets
                              .only(
                            bottom: 12,
                          ),
                          child:
                          RecommendedPropertyCard(
                            property: property,
                            variant: PropertyCardVariant.recommended,
                            onTap: () => _openProperty(property),
                          ),
                        );
                      },
                    )
                        .toList(),
                  ),
                ),
              ),
            if (nearby.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child:
                  PropertySectionHeader(
                    titleKey:
                    'nearby_property',
                    subtitleKey: 'nearby_subtitle',
                    onSeeAll: () {
                      _showAllProperties(
                        context,
                        nearby,
                        titleKey: 'nearby_property',
                        subtitleKey: 'nearby_subtitle',
                      );
                    },
                  ),
                ),
              ),
            if (nearby.isNotEmpty)
              SliverPadding(
                padding:
                const EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  30,
                ),
                sliver:
                SliverList.separated(
                  itemCount:
                  nearby.length > 6
                      ? 6
                      : nearby.length,
                  separatorBuilder:
                      (_, _) {
                    return const SizedBox(
                      height: 12,
                    );
                  },
                  itemBuilder:
                      (context, index) {
                    return RecommendedPropertyCard(
                      property: nearby[index],
                      onTap: () => _openProperty(nearby[index]),
                    );
                  },
                ),
              ),
            if (allProperties.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: PropertySectionHeader(
                    titleKey: 'all_properties',
                    subtitleKey: 'all_properties_subtitle',
                    onSeeAll: () => _showAllProperties(
                      context,
                      allProperties,
                      titleKey: 'all_properties',
                      subtitleKey: 'all_properties_subtitle',
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverList.separated(
                  itemCount: allProperties.length > 6 ? 6 : allProperties.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => RecommendedPropertyCard(
                    property: allProperties[index],
                    variant: PropertyCardVariant.nearby,
                    onTap: () => _openProperty(allProperties[index]),
                  ),
                ),
              ),
            ],
            if (rentProperties.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: PropertySectionHeader(
                    titleKey: 'properties_for_rent',
                    subtitleKey: 'properties_for_rent_subtitle',
                    onSeeAll: () => _showAllProperties(
                      context,
                      rentProperties,
                      titleKey: 'properties_for_rent',
                      subtitleKey: 'properties_for_rent_subtitle',
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverList.separated(
                  itemCount: rentProperties.length > 6 ? 6 : rentProperties.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => RecommendedPropertyCard(
                    property: rentProperties[index],
                    variant: PropertyCardVariant.nearby,
                    onTap: () => _openProperty(rentProperties[index]),
                  ),
                ),
              ),
            ],
            if (saleProperties.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: PropertySectionHeader(
                    titleKey: 'properties_for_sale',
                    subtitleKey: 'properties_for_sale_subtitle',
                    onSeeAll: () => _showAllProperties(
                      context,
                      saleProperties,
                      titleKey: 'properties_for_sale',
                      subtitleKey: 'properties_for_sale_subtitle',
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverList.separated(
                  itemCount: saleProperties.length > 6 ? 6 : saleProperties.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => RecommendedPropertyCard(
                    property: saleProperties[index],
                    variant: PropertyCardVariant.recommended,
                    onTap: () => _openProperty(saleProperties[index]),
                  ),
                ),
              ),
            ],
            if (underConstructionProperties.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: PropertySectionHeader(
                    titleKey: 'under_construction_properties',
                    subtitleKey: 'under_construction_properties_subtitle',
                    onSeeAll: () => _showAllProperties(
                      context,
                      underConstructionProperties,
                      titleKey: 'under_construction_properties',
                      subtitleKey: 'under_construction_properties_subtitle',
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverList.separated(
                  itemCount: underConstructionProperties.length > 6
                      ? 6
                      : underConstructionProperties.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => RecommendedPropertyCard(
                    property: underConstructionProperties[index],
                    variant: PropertyCardVariant.recommended,
                    onTap: () => _openProperty(
                      underConstructionProperties[index],
                    ),
                  ),
                ),
              ),
            ],
            if (home.topAgents.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: PropertySectionHeader(
                    titleKey: 'top_agents',
                    subtitleKey: 'top_agents_subtitle',
                  ),
                ),
              ),
            if (home.topAgents.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  30,
                ),
                sliver: SliverList.separated(
                  itemCount: home.topAgents.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    return TopAgentCard(
                      agent: home.topAgents[index],
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AgentDetailsPage(
                            agentId: home.topAgents[index].userId,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (featured.isEmpty &&
                recommended.isEmpty &&
                nearby.isEmpty &&
                allProperties.isEmpty &&
                rentProperties.isEmpty &&
                saleProperties.isEmpty &&
                underConstructionProperties.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding:
                    const EdgeInsets.all(
                      24,
                    ),
                    child: Text(
                      localization.translate(
                        'no_properties',
                      ),
                      textAlign:
                      TextAlign.center,
                      style:
                      Theme.of(context)
                          .textTheme
                          .bodyLarge,
                    ),
                  ),
                ),
              ),
            const SliverToBoxAdapter(
              child: SizedBox(height: 96),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildSearchResults(
      BuildContext context,
      AppLocalization localization,
      ) {
    if (_isAiSearching && _aiSearchResponse == null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisAlignment:
              MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(
                  color:
                  Theme.of(context)
                      .colorScheme
                      .primary,
                ),
                const SizedBox(height: 16),
                Text(
                  localization.translate(
                    'ai_searching',
                  ),
                  style:
                  Theme.of(context)
                      .textTheme
                      .bodyLarge,
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final response =
        _aiSearchResponse;

    if (response == null) {
      if (_aiSearchError != null) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: _aiSearchOffline
                ? NoInternetView(onRetry: _performAiSearch)
                : Center(child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 44),
                        const SizedBox(height: 12),
                        Text(_aiSearchError!, textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton(onPressed: _performAiSearch,
                          child: Text(localization.translate('try_again'))),
                      ],
                    ),
                  )),
          ),
        ];
      }
      return [
        const SliverToBoxAdapter(
          child: SizedBox(height: 20),
        ),
      ];
    }

    final filteredResults = response.properties;
    final understood = _buildUnderstandingText(response.understood, localization);

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          20,
          12,
          20,
          0,
        ),
        sliver: SliverToBoxAdapter(
          child: Container(
            padding:
            const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              Theme.of(context)
                  .colorScheme
                  .surface,
              borderRadius:
              BorderRadius.circular(18),
              border: Border.all(
                color:
                Theme.of(context)
                    .colorScheme
                    .outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      color:
                      Theme.of(context)
                          .colorScheme
                          .primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        localization.translate(
                          'recommended_property',
                        ),
                        style:
                        Theme.of(context)
                            .textTheme
                            .titleLarge,
                      ),
                    ),

                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${filteredResults.length} ${localization.translate('properties_found')}',
                  style:
                  Theme.of(context)
                      .textTheme
                      .bodyMedium,
                ),
                if (understood.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(understood, style: Theme.of(context).textTheme.bodySmall),
                ],
                if (response.understood.clarificationMessage case final message?) ...[
                  const SizedBox(height: 10),
                  Text(message),
                ],
              ],
            ),
          ),
        ),
      ),
      if (filteredResults.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: NoResultsView(
            onClear: _clearSearch,
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
          sliver: SliverList.separated(
            itemCount: filteredResults.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final result = filteredResults[index];
              return _buildAiResultCard(context, result);
            },
          ),
        ),
    ];
  }


  String _buildUnderstandingText(
      AiSearchUnderstandingModel understood,
      AppLocalization localization,
      ) {
    final parts = <String>[];

    if (understood.propertyType != null) {
      parts.add(
        understood.propertyType!,
      );
    }

    if (understood.bedrooms != null) {
      parts.add(
        '${understood.bedrooms} ${localization.translate('bedrooms')}',
      );
    }

    if (understood.bathrooms != null) {
      parts.add(
        '${understood.bathrooms} ${localization.translate('bathrooms')}',
      );
    }

    if (understood.neighborhood != null) {
      parts.add(
        understood.neighborhood!,
      );
    }

    parts.addAll(
      understood.features,
    );

    return parts.join(' • ');
  }

  Widget _buildAiResultCard(
      BuildContext context,
      AiSearchPropertyModel result,
      ) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.matchScore != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 7),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(10)),
                child: Text('${result.matchScore}% AI Match', style: TextStyle(color: theme.colorScheme.onPrimary, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        RecommendedPropertyCard(
          property: result.property,
          onTap: () => _openProperty(result.property),
        ),
      ],
    );
  }

  void _showAllProperties(
      BuildContext context,
      List<PropertyModel> properties,
      {required String titleKey, String? subtitleKey}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AllPropertiesPage(
          properties: properties,
          titleKey: titleKey,
          subtitleKey: subtitleKey,
        ),
      ),
    );
  }
}
class _CatalogPageState {
  final items = <int, PropertyModel>{};
  int nextPage = 1;
  bool hasMore = true;
  bool loading = false;
  bool failed = false;
}
