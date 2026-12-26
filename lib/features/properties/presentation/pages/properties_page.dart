import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../core/controllers/my_properties_controller.dart';
import '../../../../core/controllers/property_details_controller.dart';
import '../../../home/data/models/property_model.dart';

import '../../../../core/localization/localization.dart';
import '../../../home/presentation/widgets/property_filter_sheet.dart';
import '../../../home/presentation/widgets/property_categories.dart';
import 'add_property_page.dart';
import 'edit_my_property_page.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/my_properties_storage.dart';
import '../../../../core/widgets/no_internet_view.dart';
import '../../../../core/localization/locale_manager.dart';

class PropertiesPage extends StatefulWidget {
  const PropertiesPage({super.key});

  @override
  State<PropertiesPage> createState() => _PropertiesPageState();
}

class _PropertiesPageState extends State<PropertiesPage> {
  PropertyFilterValues _filters = const PropertyFilterValues();

  MyPropertiesController get controller => Get.find<MyPropertiesController>();

  @override
  void initState() {
    super.initState();
    controller.initialize();
  }

  Future<void> _showFilters() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .90,
        child: PropertyFilterSheet(
          initialValues: _filters,
          onApply: (value) {
            setState(() => _filters = value);
            controller.setFilters(value);
          },
        ),
      ),
    );
  }

  Future<void> _openAddProperty() async {
    final result = await Navigator.of(
      context,
    ).push<dynamic>(MaterialPageRoute(builder: (_) => const AddPropertyPage()));
    if (!mounted || (result != true && result is! int && result is! Map)) {
      return;
    }

    // Only display listings returned by /api/my-properties. A successful
    // POST without a returned ID is never interpreted as a local listing.
    if (result is Map<String, dynamic> && controller.hasLoaded) {
      controller.prepend(PropertyModel.fromJson(result));
    }
    await controller.reload();
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          AppLocalization.of(context).translate('property_added_successfully'),
        ),
      ),
    );
  }

  Future<void> _deleteProperty(PropertyModel property) async {
    final ar = LocaleManager.instance.isArabic;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ar ? 'حذف العقار؟' : 'Delete property?'),
        content: Text(
          ar
              ? 'هل تريد حذف «${property.displayTitle}»؟ لا يمكن التراجع عن ذلك.'
              : 'Delete "${property.displayTitle}"? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(ar ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      if (property.id > 0) {
        await ApiClient.delete(
          ApiEndpoints.myProperty(property.id),
          authenticated: true,
        );
      }
      await MyPropertiesStorage.removeCachedProperty(property.id);
      controller.properties.removeWhere((item) => item.id == property.id);
      controller.properties.refresh();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ar ? 'تم حذف العقار.' : 'Property deleted.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${ar ? 'تعذر حذف العقار' : 'Could not delete property'}: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
    }
  }

  Future<void> _load() => controller.reload();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localization = AppLocalization.of(context);
    return Obx(() {
      final properties = controller.filtered;
      final loading = controller.isLoading.value;
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(localization.translate('my_properties')),
          actions: [
            IconButton(
              tooltip: localization.translate('add_property'),
              onPressed: _openAddProperty,
              icon: const Icon(Icons.add_rounded),
            ),
            IconButton(
              tooltip: localization.translate('refresh'),
              onPressed: loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: _buildBody(context, theme, localization, properties),
        ),
      );
    });
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    AppLocalization localization,
    List<PropertyModel> properties,
  ) {
    final loading = controller.isLoading.value;
    if (loading && controller.properties.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(
            height: 500,
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }

    final error = controller.error.value;
    if (error != null && controller.properties.isEmpty) {
      if (controller.offline.value && controller.properties.isEmpty) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * .65,
              child: NoInternetView(onRetry: _load),
            ),
          ],
        );
      }
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * .45,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 42,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _load,
                      child: Text(localization.translate('try_again')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final bottomNavigationSpace = MediaQuery.paddingOf(context).bottom + 156;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (loading) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (error != null)
          SliverToBoxAdapter(
            child: ListTile(
              title: Text(error),
              trailing: IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: PropertyCategories(
            onCategorySelected: (typeId) {
              controller.setTypeId(typeId);
              _filters = _filters.copyWith(clearCategoryId: true);
              controller.setFilters(_filters);
              setState(() {});
            },
            onMoreFilters: _showFilters,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${properties.length} ${localization.translate('properties')}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _openAddProperty,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(localization.translate('add_property')),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, bottomNavigationSpace),
          sliver: properties.isEmpty
              ? SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.home_work_outlined,
                            size: 54,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            localization.translate('no_my_properties'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            localization.translate('add_first_property'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: _openAddProperty,
                            icon: const Icon(Icons.add_rounded),
                            label: Text(localization.translate('add_property')),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : SliverList.separated(
                  itemCount: properties.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final property = properties[index];
                    return _MyPropertyCard(
                      property: property,
                      onEdit: () async {
                        final changed = await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder: (_) =>
                                EditMyPropertyPage(property: property),
                          ),
                        );
                        if (changed == true) await controller.reload();
                      },
                      onDelete: () => _deleteProperty(property),
                      onTap: property.id > 0
                          ? () {
                              Get.find<PropertyDetailsController>().setProperty(
                                property,
                              );
                              Navigator.pushNamed(
                                context,
                                '/property-details',
                                arguments: property.id,
                              );
                            }
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

String _humanizeStatus(String value) {
  final normalized = value.replaceAll('_', ' ').replaceAll('-', ' ').trim();
  if (normalized.isEmpty) return 'Pending';

  return normalized
      .split(RegExp(r'\s+'))
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

class _MyPropertyCard extends StatelessWidget {
  const _MyPropertyCard({
    required this.property,
    this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final PropertyModel property;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalization.of(context);
    final status = property.normalizedApprovalStatus;
    final isPending = status == 'pending';
    final isApproved = status == 'approved';
    final statusColor = isApproved
        ? const Color(0xFF16A34A)
        : status == 'rejected'
        ? const Color(0xFFDC2626)
        : const Color(0xFFF59E0B);
    final statusLabel = switch (status) {
      'approved' => localization.translate('approved'),
      'rejected' => localization.translate('rejected'),
      'pending' => localization.translate('pending'),
      _ =>
        status.isEmpty
            ? (LocaleManager.instance.isArabic ? 'غير محدد' : 'Not provided')
            : _humanizeStatus(status),
    };
    final title = property.displayTitle.trim().isEmpty
        ? localization.translate('property')
        : property.displayTitle.trim();
    final details = <String>[];
    if (property.bedrooms > 0) {
      details.add('${property.bedrooms} ${localization.translate('bedrooms')}');
    }
    if (property.bathrooms > 0) {
      details.add(
        '${property.bathrooms} ${localization.translate('bathrooms')}',
      );
    }
    if (property.areaSqft > 0) {
      details.add(
        '${property.areaSqft.round()} ${localization.translate('area_unit')}',
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final location = _propertyLocation(context);
    final imageUrl = property.primaryImage?.imageUrl.trim() ?? '';
    final placeholder = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Icon(
          Icons.apartment_rounded,
          size: 32,
          color: colors.onPrimaryContainer,
        ),
      ),
    );

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    return SizedBox(
                      height: (constraints.maxWidth * .48).clamp(124.0, 208.0),
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (imageUrl.isEmpty)
                            placeholder
                          else
                            Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => placeholder,
                            ),
                          PositionedDirectional(
                            top: 10,
                            start: 10,
                            end: 10,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isApproved
                                            ? Icons.check_circle_outline_rounded
                                            : isPending
                                            ? Icons.schedule_rounded
                                            : status == 'rejected'
                                            ? Icons.cancel_outlined
                                            : Icons.info_outline_rounded,
                                        size: 16,
                                        color: status.isEmpty
                                            ? colors.onSurfaceVariant
                                            : statusColor,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          statusLabel,
                                          style: theme.textTheme.labelMedium,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (location.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 16,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                location,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (property.price > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          _formatPropertyPrice(),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            for (final detail in details)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    detail,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (onEdit != null || onDelete != null) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Wrap(
                spacing: 4,
                children: [
                  if (onEdit != null)
                    TextButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(localization.translate('edit')),
                    ),
                  if (onDelete != null)
                    TextButton.icon(
                      onPressed: onDelete,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.error,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: Text(localization.translate('delete')),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _propertyLocation(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final location = property.location;
    if (location == null) return '';
    if (isArabic) {
      return (location.neighborhoodAr?.trim().isNotEmpty == true
              ? location.neighborhoodAr!
              : (location.neighborhoodName ?? location.addressLine1))
          .trim();
    }
    return (location.neighborhoodEn?.trim().isNotEmpty == true
            ? location.neighborhoodEn!
            : (location.neighborhoodName ?? location.addressLine1))
        .trim();
  }

  String _formatPropertyPrice() {
    final amount = property.price;
    final currency = property.currency.trim();
    final formatted = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    return '$currency $formatted'.trim();
  }
}
