import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../core/controllers/my_properties_controller.dart';
import '../../../../core/controllers/property_details_controller.dart';
import '../../../home/data/models/property_model.dart';

import '../../../../core/localization/localization.dart';
import '../../../home/presentation/widgets/recommended_property_card.dart';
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

  MyPropertiesController get controller =>
      Get.find<MyPropertiesController>();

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
    final result = await Navigator.of(context).push<dynamic>(
      MaterialPageRoute(builder: (_) => const AddPropertyPage()),
    );
    if (!mounted ||
        (result != true && result is! int && result is! Map)) {
      return;
    }

    // Only display listings returned by /api/my-properties. A successful
    // POST without a returned ID is never interpreted as a local listing.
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
        content: Text(ar ? 'هل تريد حذف «${property.displayTitle}»؟ لا يمكن التراجع عن ذلك.' : 'Delete "${property.displayTitle}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(ar ? 'حذف' : 'Delete')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      if (property.id > 0) {
        await ApiClient.delete(ApiEndpoints.myProperty(property.id), authenticated: true);
      }
      await MyPropertiesStorage.removeCachedProperty(property.id);
      controller.properties.removeWhere((item) => item.id == property.id);
      controller.properties.refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ar ? 'تم حذف العقار.' : 'Property deleted.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${ar ? 'تعذر حذف العقار' : 'Could not delete property'}: ${e.toString().replaceFirst('Exception: ', '')}')),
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
    if (loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [SizedBox(height: 500, child: Center(child: CircularProgressIndicator()))],
      );
    }

    final error = controller.error.value;
    if (error != null) {
      final lowerError = error.toLowerCase();
      if (lowerError.contains('socket') || lowerError.contains('network') ||
          lowerError.contains('internet') || lowerError.contains('connection') ||
          lowerError.contains('network unavailable') || lowerError.contains('failed host lookup')) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [SizedBox(height: MediaQuery.sizeOf(context).height * .65,
            child: NoInternetView(onRetry: _load))],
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
                    Icon(Icons.error_outline_rounded, size: 42, color: theme.colorScheme.error),
                    const SizedBox(height: 12),
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _load, child: Text(localization.translate('try_again'))),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final bottomNavigationSpace =
        MediaQuery.paddingOf(context).bottom + 156;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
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
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${properties.length} ${localization.translate('properties')}',
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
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
                    MaterialPageRoute(builder: (_) => EditMyPropertyPage(property: property)),
                  );
                  if (changed == true) await controller.reload();
                },
                onDelete: () => _deleteProperty(property),
                onTap: property.id > 0
                    ? () {
                  Get.find<PropertyDetailsController>().setProperty(property);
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
  final normalized = value
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .trim();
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
  const _MyPropertyCard({required this.property, this.onTap, this.onEdit, this.onDelete});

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
      _ => status.isEmpty ? (LocaleManager.instance.isArabic ? 'غير محدد' : 'Not provided') : _humanizeStatus(status),
    };
    final title = property.displayTitle.trim().isEmpty
        ? localization.translate('property')
        : property.displayTitle.trim();
    final details = <String>[];
    if (property.bedrooms > 0) {
      details.add('${property.bedrooms} ${localization.translate('bedrooms')}');
    }
    if (property.bathrooms > 0) {
      details.add('${property.bathrooms} ${localization.translate('bathrooms')}');
    }
    if (property.areaSqft > 0) {
      details.add('${property.areaSqft.round()} ${localization.translate('area_unit')}');
    }

    final theme = Theme.of(context);
    final cardBackground = theme.colorScheme.surface;
    final cardBorder = theme.colorScheme.outlineVariant;
    final primaryText = theme.colorScheme.onSurface;
    final secondaryText = theme.colorScheme.onSurfaceVariant;
    final accentBlue = theme.colorScheme.primary;
    final chipBackground = theme.colorScheme.surfaceContainerHighest;

    return Material(
      color: cardBackground,
      borderRadius: BorderRadius.circular(19),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(19),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 15, 15, 15),
          decoration: BoxDecoration(
            color: cardBackground,
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: cardBorder.withValues(alpha: .85), width: 1),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.shadow.withValues(alpha: .045),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _CardActionButton(
                    icon: Icons.delete_outline_rounded,
                    tooltip: 'Delete property',
                    color: const Color(0xFFFF4D5E),
                    onTap: onDelete,
                  ),
                  const SizedBox(width: 5),
                  _CardActionButton(
                    icon: Icons.edit_rounded,
                    tooltip: 'Edit property',
                    color: const Color(0xFFE7EDF7),
                    onTap: onEdit,
                    compact: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Icon(Icons.location_on_outlined,
                                size: 12, color: accentBlue),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                _propertyLocation(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: secondaryText,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: SizedBox(
                      width: 86,
                      height: 86,
                      child: property.primaryImage?.imageUrl.isNotEmpty == true
                          ? Image.network(
                              property.primaryImage!.imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: accentBlue.withValues(alpha: .10),
                                alignment: Alignment.center,
                                child: Icon(Icons.apartment_rounded, size: 25, color: accentBlue),
                              ),
                            )
                          : Container(
                              color: accentBlue.withValues(alpha: .10),
                              alignment: Alignment.center,
                              child: Icon(Icons.apartment_rounded, size: 25, color: accentBlue),
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (details.isNotEmpty)
                    Expanded(
                      child: SizedBox(
                        height: 24,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          itemCount: details.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 5),
                          itemBuilder: (context, index) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: chipBackground,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              details[index],
                              maxLines: 1,
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),

                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isApproved
                              ? Icons.check_circle_outline_rounded
                              : isPending
                              ? Icons.schedule_rounded
                              : Icons.cancel_outlined,
                          color: Colors.white,
                          size: 12,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          statusLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      _formatPropertyPrice(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: accentBlue,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
          : (location.neighborhoodName ?? location.addressLine1 ?? ''))
          .trim();
    }
    return (location.neighborhoodEn?.trim().isNotEmpty == true
        ? location.neighborhoodEn!
        : (location.neighborhoodName ?? location.addressLine1 ?? ''))
        .trim();
  }

  String _formatPropertyPrice(BuildContext context) {
    final amount = property.price;
    final currency = property.currency.trim().isEmpty ? 'USD' : property.currency.trim();
    final formatted = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    return '$currency $formatted';
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xFF172337),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: compact ? 29 : 34,
            height: compact ? 29 : 34,
            child: Icon(icon, size: compact ? 15 : 17, color: color),
          ),
        ),
      ),
    );
  }
}

