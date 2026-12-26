import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../agent_controller.dart';
import '../widgets/agent_access.dart';
import '../../data/models/agent_property.dart';
import '../../../properties/presentation/pages/add_property_page.dart';
import '../../../../core/widgets/no_internet_view.dart';
import '../../../../core/localization/locale_manager.dart';

String _label(String ar, String en) =>
    LocaleManager.instance.isArabic ? ar : en;

enum AgentDashboardSection { overview, properties, places }

class AgentDashboardPage extends StatelessWidget {
  const AgentDashboardPage({
    super.key,
    this.section = AgentDashboardSection.overview,
  });

  final AgentDashboardSection section;

  @override
  Widget build(BuildContext context) =>
      AgentAccess(child: _AgentDashboardPageContent(section: section));
}

class _AgentDashboardPageContent extends StatefulWidget {
  const _AgentDashboardPageContent({required this.section});

  final AgentDashboardSection section;

  @override
  State<_AgentDashboardPageContent> createState() => _AgentDashboardPageState();
}

class _AgentDashboardPageState extends State<_AgentDashboardPageContent> {
  late final AgentController controller;
  AgentDataSection _listingStatus = AgentDataSection.pending;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<AgentController>()
        ? Get.find<AgentController>()
        : Get.put(AgentController(), permanent: true);
    _load(force: false);
  }

  Future<void> _load({bool force = true}) => controller.load(
    force: force,
    sections: switch (widget.section) {
      AgentDashboardSection.overview => AgentDataSection.values,
      AgentDashboardSection.properties => [_listingStatus],
      AgentDashboardSection.places => const [AgentDataSection.places],
    },
  );

  String _listingLabel(AgentDataSection section) => switch (section) {
    AgentDataSection.pending => _label('قيد المراجعة', 'Pending'),
    AgentDataSection.approved => _label('مقبول', 'Approved'),
    AgentDataSection.rejected => _label('مرفوض', 'Rejected'),
    AgentDataSection.places => _label('الأماكن', 'Places'),
  };

  Widget _listings(AgentDataSection section) {
    final properties = switch (section) {
      AgentDataSection.pending => controller.pending,
      AgentDataSection.approved => controller.approved,
      AgentDataSection.rejected => controller.rejected,
      AgentDataSection.places => throw StateError('Expected a listing status'),
    };
    return _section(
      section,
      _PropertyGroup(
        title: _listingLabel(section),
        properties: properties,
        total: controller.totals[section],
        actions: section == AgentDataSection.pending,
        onApprove: _approve,
        onReject: _reject,
      ),
    );
  }

  Widget _section(AgentDataSection section, Widget content) {
    final error = controller.sectionErrors[section];
    if (controller.completed.contains(section)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          content,
          if (error != null) Text(error, textAlign: TextAlign.center),
          if (error != null || controller.more.contains(section))
            Center(
              child: TextButton(
                onPressed: controller.loadingSections.contains(section)
                    ? null
                    : () => error == null
                          ? controller.loadMore(section)
                          : controller.retry(section),
                child: Text(
                  error == null
                      ? _label('تحميل المزيد', 'Load more')
                      : _label('إعادة المحاولة', 'Retry'),
                ),
              ),
            ),
        ],
      );
    }
    if (error != null) {
      return ListTile(
        title: Text(_listingLabel(section)),
        subtitle: Text(error),
        trailing: IconButton(
          tooltip: _label('إعادة المحاولة', 'Retry'),
          onPressed: () => controller.retry(section),
          icon: const Icon(Icons.refresh_rounded),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final showProperties = widget.section != AgentDashboardSection.places;
    final showPlaces = widget.section != AgentDashboardSection.properties;
    final overview = widget.section == AgentDashboardSection.overview;
    final inset = ((MediaQuery.sizeOf(context).width - 820) / 2).clamp(
      16.0,
      double.infinity,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget.section) {
          AgentDashboardSection.overview => _label(
            'لوحة الوكيل',
            'Agent dashboard',
          ),
          AgentDashboardSection.properties => _label(
            'عقارات الوكالة',
            'Agency listings',
          ),
          AgentDashboardSection.places => _label(
            'أماكن الوكالة',
            'Agency places',
          ),
        }),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: SizedBox(
            height: 3,
            child: Obx(
              () => controller.isLoading.value
                  ? const LinearProgressIndicator()
                  : const SizedBox.expand(),
            ),
          ),
        ),
        actions: [
          Obx(
            () => IconButton(
              tooltip: _label('تحديث', 'Refresh'),
              onPressed: controller.isLoading.value ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: Obx(() {
        if (!controller.hasLoaded.value &&
            !controller.isLoading.value &&
            controller.offline.value) {
          return NoInternetView(onRetry: _load);
        }
        return RefreshIndicator.noSpinner(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(inset, 12, inset, 36),
            children: [
              if (overview) ...[
                _BackendStatusGrid(controller: controller),
                const SizedBox(height: 20),
              ],
              if (widget.section == AgentDashboardSection.properties) ...[
                Wrap(
                  spacing: 8,
                  children: [
                    for (final section in AgentController.propertySections)
                      ChoiceChip(
                        label: Text(_listingLabel(section)),
                        selected: section == _listingStatus,
                        onSelected: (selected) {
                          if (!selected || section == _listingStatus) return;
                          setState(() => _listingStatus = section);
                          _load(force: false);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _listings(_listingStatus),
              ],
              if (overview)
                for (final section in AgentController.propertySections)
                  _listings(section),
              if (showPlaces)
                _section(
                  AgentDataSection.places,
                  _PoiGroup(
                    pois: controller.pois,
                    onAdd: () => _openPoiEditor(),
                    onEdit: _openPoiEditor,
                    onDelete: _deletePoi,
                  ),
                ),
              const SizedBox(height: 18),
              if (showProperties)
                FilledButton.icon(
                  onPressed: () async {
                    final saved = await Navigator.push<Object?>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AddPropertyPage(),
                      ),
                    );
                    if (mounted && (saved == true || saved is Map))
                      await _load();
                  },
                  icon: const Icon(Icons.add_home_work_rounded),
                  label: Text(_label('إضافة عقار', 'Add property')),
                ),
            ],
          ),
        );
      }),
    );
  }

  Future<void> _approve(int id) async {
    try {
      await controller.approve(id);
      if (mounted) _message(_label('تم قبول العقار.', 'Listing approved.'));
    } catch (_) {
      if (mounted)
        _message(
          _label('تعذّر قبول العقار.', 'Could not approve the listing.'),
        );
    }
  }

  Future<void> _reject(int id) async {
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label('رفض العقار', 'Reject property')),
        content: TextField(
          controller: reasonController,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: _label('السبب', 'Reason'),
            hintText: _label(
              'سبب الرفض (اختياري)',
              'Optional rejection reason',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_label('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, reasonController.text),
            child: Text(_label('رفض', 'Reject')),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null) return;
    try {
      await controller.reject(id, reason: reason);
    } catch (_) {
      if (!mounted) return;
      _message(
        _label(
          'تعذّر تنفيذ الإجراء. جرّب مرة ثانية.',
          'Could not complete the action. Please try again.',
        ),
      );
    }
  }

  Future<void> _openPoiEditor([Map<String, dynamic>? existing]) async {
    final name = TextEditingController(
      text: (existing?['name'] ?? existing?['title'] ?? '').toString(),
    );
    final category = TextEditingController(
      text: (existing?['category'] ?? existing?['type'] ?? '').toString(),
    );
    final subcategory = TextEditingController(
      text: (existing?['subcategory'] ?? '').toString(),
    );
    final icon = TextEditingController(
      text: (existing?['icon'] ?? '').toString(),
    );
    final latitude = TextEditingController(
      text: (existing?['latitude'] ?? '').toString(),
    );
    final longitude = TextEditingController(
      text: (existing?['longitude'] ?? '').toString(),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          existing == null
              ? _label('إضافة مكان', 'Add place')
              : _label('تعديل المكان', 'Edit place'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(name, _label('الاسم', 'Name')),
              _dialogField(category, _label('الفئة', 'Category')),
              _dialogField(subcategory, _label('الفئة الفرعية', 'Subcategory')),
              _dialogField(icon, _label('الأيقونة', 'Icon')),
              _dialogField(
                latitude,
                _label('خط العرض', 'Latitude'),
                number: true,
              ),
              _dialogField(
                longitude,
                _label('خط الطول', 'Longitude'),
                number: true,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_label('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              existing == null ? _label('إضافة', 'Add') : _label('حفظ', 'Save'),
            ),
          ),
        ],
      ),
    );

    if (saved != true) {
      for (final c in [
        name,
        category,
        subcategory,
        icon,
        latitude,
        longitude,
      ]) {
        c.dispose();
      }
      return;
    }

    final body = <String, dynamic>{
      'name': name.text.trim(),
      'category': category.text.trim(),
      'subcategory': subcategory.text.trim(),
      'latitude': double.tryParse(latitude.text.trim()),
      'longitude': double.tryParse(longitude.text.trim()),
      'icon': icon.text.trim(),
    };

    for (final c in [name, category, subcategory, icon, latitude, longitude]) {
      c.dispose();
    }

    try {
      if (existing == null) {
        await controller.createPoi(body);
      } else {
        final id = int.tryParse(
          (existing['id'] ?? existing['osm_id'] ?? '').toString(),
        );
        if (id == null)
          throw Exception('POI id was not returned by the backend.');
        await controller.updatePoi(id, body);
      }
    } catch (_) {
      if (mounted)
        _message(
          _label(
            'تعذّر تنفيذ الإجراء. جرّب مرة ثانية.',
            'Could not complete the action. Please try again.',
          ),
        );
    }
  }

  Future<void> _deletePoi(Map<String, dynamic> poi) async {
    final id = int.tryParse((poi['id'] ?? poi['osm_id'] ?? '').toString());
    if (id == null) {
      _message(
        _label('ما وصل معرّف لهذا المكان.', 'This POI has no backend id.'),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label('حذف المكان؟', 'Delete POI?')),
        content: Text((poi['name'] ?? poi['title'] ?? 'This POI').toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_label('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_label('حذف', 'Delete')),
          ),
        ],
      ),
    );
    if (yes != true) return;

    try {
      await controller.deletePoi(id);
    } catch (_) {
      if (mounted)
        _message(
          _label(
            'تعذّر تنفيذ الإجراء. جرّب مرة ثانية.',
            'Could not complete the action. Please try again.',
          ),
        );
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _dialogField(
    TextEditingController controller,
    String label, {
    bool number = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}

class _BackendStatusGrid extends StatelessWidget {
  const _BackendStatusGrid({required this.controller});
  final AgentController controller;

  @override
  Widget build(BuildContext context) {
    final values = [
      if (controller.completed.contains(AgentDataSection.pending))
        (
          _label('قيد المراجعة', 'Pending'),
          controller.totals[AgentDataSection.pending] ??
              controller.pending.length,
          Icons.hourglass_top_rounded,
        ),
      if (controller.completed.contains(AgentDataSection.approved))
        (
          _label('مقبول', 'Approved'),
          controller.totals[AgentDataSection.approved] ??
              controller.approved.length,
          Icons.check_circle_rounded,
        ),
      if (controller.completed.contains(AgentDataSection.rejected))
        (
          _label('مرفوض', 'Rejected'),
          controller.totals[AgentDataSection.rejected] ??
              controller.rejected.length,
          Icons.cancel_rounded,
        ),
      if (controller.completed.contains(AgentDataSection.places))
        (
          _label('الأماكن', 'POIs'),
          controller.totals[AgentDataSection.places] ?? controller.pois.length,
          Icons.location_on_rounded,
        ),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: values.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        mainAxisExtent: 100,
        crossAxisSpacing: 9,
        mainAxisSpacing: 9,
      ),
      itemBuilder: (_, i) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          children: [
            Icon(values[i].$3, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${values[i].$2}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  Text(
                    values[i].$1,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PropertyGroup extends StatelessWidget {
  const _PropertyGroup({
    required this.title,
    required this.properties,
    this.total,
    this.actions = false,
    this.onApprove,
    this.onReject,
  });

  final String title;
  final List<AgentProperty> properties;
  final int? total;
  final bool actions;
  final Future<void> Function(int id)? onApprove;
  final Future<void> Function(int id)? onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$title (${total ?? properties.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (properties.isEmpty)
            _EmptyBox(
              text: _label(
                'لا توجد عقارات في هذه القائمة.',
                'No listings in this section.',
              ),
            )
          else
            ...properties.map(
              (property) => _BackendPropertyCard(
                property: property,
                actions: actions,
                onApprove: onApprove,
                onReject: onReject,
              ),
            ),
        ],
      ),
    );
  }
}

class _BackendPropertyCard extends StatelessWidget {
  const _BackendPropertyCard({
    required this.property,
    required this.actions,
    this.onApprove,
    this.onReject,
  });

  final AgentProperty property;
  final bool actions;
  final Future<void> Function(int id)? onApprove;
  final Future<void> Function(int id)? onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = switch (property.status) {
      'pending' => _label('قيد المراجعة', 'Pending'),
      'approved' => _label('مقبول', 'Approved'),
      'rejected' => _label('مرفوض', 'Rejected'),
      _ => property.status,
    };
    final raw = property.raw;
    final fields = [
      (_label('الوصف', 'Description'), raw['description']),
      (_label('نوع العقار', 'Property type'), raw['property_type']),
      (_label('الغرف', 'Bedrooms'), raw['bedrooms']),
      (_label('الحمامات', 'Bathrooms'), raw['bathrooms']),
      (_label('المساحة (قدم²)', 'Area (sq ft)'), raw['area_sqft']),
      (_label('سبب الرفض', 'Rejection reason'), raw['rejection_reason']),
    ].where((field) => field.$2?.toString().trim().isNotEmpty == true).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        leading: _PropertyImage(url: property.imageUrl),
        title: Text(
          property.title.isEmpty ? 'Property #${property.id}' : property.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            [
              if (status.isNotEmpty) status,
              if (property.price.isNotEmpty) property.price,
              if (property.address.isNotEmpty) property.address,
            ].join(' • '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        children: [
          if (actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: onApprove == null
                        ? null
                        : () => onApprove!(property.id),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(_label('قبول', 'Approve')),
                  ),
                  OutlinedButton.icon(
                    onPressed: onReject == null
                        ? null
                        : () => onReject!(property.id),
                    icon: const Icon(Icons.cancel_outlined),
                    label: Text(_label('رفض', 'Reject')),
                  ),
                ],
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              _label('تفاصيل العقار', 'Listing details'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (fields.isEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _label('لا توجد تفاصيل إضافية.', 'No additional details.'),
              ),
            )
          else
            for (final (label, value) in fields)
              _BackendField(keyName: label, value: value.toString()),
        ],
      ),
    );
  }
}

class _BackendField extends StatelessWidget {
  const _BackendField({required this.keyName, required this.value});
  final String keyName;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            keyName,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
          ),
          const SizedBox(height: 3),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PoiGroup extends StatelessWidget {
  const _PoiGroup({
    required this.pois,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final List<Map<String, dynamic>> pois;
  final VoidCallback onAdd;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _label(
                  'أماكن الوكالة (${pois.length})',
                  'Agency places (${pois.length})',
                ),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            IconButton(onPressed: onAdd, icon: const Icon(Icons.add_rounded)),
          ],
        ),
        const SizedBox(height: 7),
        if (pois.isEmpty)
          _EmptyBox(text: _label('لا توجد أماكن مسجّلة.', 'No places listed.'))
        else
          ...pois.map(
            (poi) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                leading: const CircleAvatar(child: Icon(Icons.place_outlined)),
                title: Text(
                  (poi['name'] ?? poi['title'] ?? 'POI').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if ((poi['category'] ?? poi['type'] ?? '')
                        .toString()
                        .isNotEmpty)
                      (poi['category'] ?? poi['type']).toString(),
                  ].join(' • '),
                ),
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: () => onEdit(poi),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(_label('تعديل', 'Edit')),
                      ),
                      TextButton.icon(
                        onPressed: () => onDelete(poi),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: Text(_label('حذف', 'Delete')),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      children: [
                        if (poi['subcategory'] case final value?)
                          _BackendField(
                            keyName: _label('الفئة الفرعية', 'Subcategory'),
                            value: value.toString(),
                          ),
                        if (poi['latitude'] case final value?)
                          _BackendField(
                            keyName: _label('خط العرض', 'Latitude'),
                            value: value.toString(),
                          ),
                        if (poi['longitude'] case final value?)
                          _BackendField(
                            keyName: _label('خط الطول', 'Longitude'),
                            value: value.toString(),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PropertyImage extends StatelessWidget {
  const _PropertyImage({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return const CircleAvatar(child: Icon(Icons.home_work_outlined));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        url,
        width: 54,
        height: 54,
        fit: BoxFit.cover,
        cacheWidth: (64 * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) =>
            const CircleAvatar(child: Icon(Icons.home_work_outlined)),
      ),
    );
  }
}

class _EmptyBox extends StatelessWidget {
  const _EmptyBox({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(
        context,
      ).colorScheme.surfaceContainerHighest.withValues(alpha: .45),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(text),
  );
}
