import 'package:flutter/material.dart';

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../home/data/models/property_model.dart';
import '../../../../core/localization/locale_manager.dart';

/// Edit form for the fields accepted by the existing Laravel PUT endpoint.
/// The page deliberately keeps the same grouped/form-card visual language as
/// Add Property, without changing backend routes or payload ownership.
class EditMyPropertyPage extends StatefulWidget {
  const EditMyPropertyPage({super.key, required this.property});
  final PropertyModel property;

  @override
  State<EditMyPropertyPage> createState() => _EditMyPropertyPageState();
}

class _EditMyPropertyPageState extends State<EditMyPropertyPage> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _area;
  late final TextEditingController _bedrooms;
  late final TextEditingController _bathrooms;
  late final TextEditingController _address;
  late final TextEditingController _building;
  late final TextEditingController _yearBuilt;
  late final TextEditingController _floor;
  late final TextEditingController _floors;
  bool _saving = false;

  bool get _ar => LocaleManager.instance.isArabic;

  @override
  void initState() {
    super.initState();
    final p = widget.property;
    _title = TextEditingController(text: p.title);
    _description = TextEditingController(text: p.description);
    _price = TextEditingController(text: p.price == 0 ? '' : p.price.toStringAsFixed(0));
    _area = TextEditingController(text: p.areaSqft == 0 ? '' : p.areaSqft.toStringAsFixed(0));
    _bedrooms = TextEditingController(text: p.bedrooms.toString());
    _bathrooms = TextEditingController(text: p.bathrooms.toString());
    _address = TextEditingController(text: p.location?.addressLine1 ?? '');
    _building = TextEditingController(text: p.location?.buildingName ?? '');
    _yearBuilt = TextEditingController(text: p.yearBuilt?.toString() ?? '');
    _floor = TextEditingController(text: p.floorNumber?.toString() ?? '');
    _floors = TextEditingController(text: p.totalFloors?.toString() ?? '');
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _price, _area, _bedrooms, _bathrooms, _address, _building, _yearBuilt, _floor, _floors]) { c.dispose(); }
    super.dispose();
  }

  Future<void> _save() async {
    final id = widget.property.id;
    if (id <= 0) {
      _message(_ar ? 'هذا العقار لم تتم مزامنته بعد. حدّث عقاراتي قبل التعديل.' : 'This property is not synced yet. Refresh My Properties before editing.');
      return;
    }
    final price = double.tryParse(_price.text.trim());
    if (_title.text.trim().isEmpty || price == null || price < 0) {
      _message(_ar ? 'أدخلي عنواناً وسعراً صحيحاً.' : 'Enter a title and a valid price.');
      return;
    }
    setState(() => _saving = true);
    try {
      await ApiClient.put(
        ApiEndpoints.myProperty(id),
        authenticated: true,
        body: {
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'price': price,
          if (double.tryParse(_area.text.trim()) != null) 'area_sqft': double.parse(_area.text.trim()),
          if (int.tryParse(_bedrooms.text.trim()) != null) 'bedrooms': int.parse(_bedrooms.text.trim()),
          if (int.tryParse(_bathrooms.text.trim()) != null) 'bathrooms': int.parse(_bathrooms.text.trim()),
          if (_address.text.trim().isNotEmpty) 'address_line_1': _address.text.trim(),
          if (_building.text.trim().isNotEmpty) 'building_name': _building.text.trim(),
          if (int.tryParse(_yearBuilt.text.trim()) != null) 'year_built': int.parse(_yearBuilt.text.trim()),
          if (int.tryParse(_floor.text.trim()) != null) 'floor_number': int.parse(_floor.text.trim()),
          if (int.tryParse(_floors.text.trim()) != null) 'total_floors': int.parse(_floors.text.trim()),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _message('${_ar ? 'تعذر تعديل العقار' : 'Could not update property'}: ${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: Text(_ar ? 'تعديل العقار' : 'Edit property'), centerTitle: false),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(gradient: LinearGradient(colors: [cs.primary.withValues(alpha: .13), cs.surface]), borderRadius: BorderRadius.circular(22), border: Border.all(color: cs.outlineVariant)),
              child: Row(children: [Container(width: 48, height: 48, decoration: BoxDecoration(color: cs.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(15)), child: Icon(Icons.edit_outlined, color: cs.primary, size: 26)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_ar ? 'تعديل بيانات العقار' : 'Update your property', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)), const SizedBox(height: 4), Text(_ar ? 'عدّلي التفاصيل ثم احفظي التغييرات.' : 'Update the details below and save your changes.', style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant))]))]),
            ),
            const SizedBox(height: 18),
            _section(context, Icons.home_work_outlined, _ar ? 'المعلومات الأساسية' : 'Basic information', [
              _field(_title, _ar ? 'عنوان العقار *' : 'Property title *', icon: Icons.title_rounded),
              _field(_description, _ar ? 'الوصف' : 'Description', icon: Icons.notes_rounded, maxLines: 4),
            ]),
            const SizedBox(height: 14),
            _section(context, Icons.payments_outlined, _ar ? 'السعر والمساحة' : 'Price & area', [
              _field(_price, '${_ar ? 'السعر' : 'Price'} (${widget.property.currency}) *', icon: Icons.attach_money_rounded, keyboard: const TextInputType.numberWithOptions(decimal: true)),
              _field(_area, _ar ? 'المساحة (قدم²)' : 'Area (sqft)', icon: Icons.square_foot_rounded, keyboard: TextInputType.number),
              Row(children: [Expanded(child: _field(_bedrooms, _ar ? 'غرف النوم' : 'Bedrooms', icon: Icons.bed_outlined, keyboard: TextInputType.number)), const SizedBox(width: 10), Expanded(child: _field(_bathrooms, _ar ? 'الحمامات' : 'Bathrooms', icon: Icons.bathtub_outlined, keyboard: TextInputType.number))]),
            ]),
            const SizedBox(height: 14),
            _section(context, Icons.location_on_outlined, _ar ? 'الموقع' : 'Location', [
              _field(_address, _ar ? 'العنوان' : 'Address', icon: Icons.place_outlined),
              _field(_building, _ar ? 'اسم المبنى' : 'Building name', icon: Icons.apartment_rounded),
            ]),
            const SizedBox(height: 14),
            _section(context, Icons.domain_outlined, _ar ? 'تفاصيل إضافية' : 'Additional details', [
              Row(children: [Expanded(child: _field(_yearBuilt, _ar ? 'سنة البناء' : 'Year built', icon: Icons.calendar_month_outlined, keyboard: TextInputType.number)), const SizedBox(width: 10), Expanded(child: _field(_floor, _ar ? 'رقم الطابق' : 'Floor', icon: Icons.layers_outlined, keyboard: TextInputType.number))]),
              _field(_floors, _ar ? 'عدد الطوابق في المبنى' : 'Total floors in building', icon: Icons.stairs_outlined, keyboard: TextInputType.number),
              _readOnlyFact(context, _ar ? 'نوع العرض' : 'Listing type', widget.property.isForRent ? (_ar ? 'للإيجار' : 'For rent') : widget.property.isForSale ? (_ar ? 'للبيع' : 'For sale') : (widget.property.listingType.isEmpty ? '—' : widget.property.listingType)),
              _readOnlyFact(context, _ar ? 'حالة الموافقة' : 'Approval status', widget.property.normalizedApprovalStatus),
            ]),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
              icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined),
              label: Text(_saving ? (_ar ? 'جارٍ الحفظ…' : 'Saving…') : (_ar ? 'حفظ التعديلات' : 'Save changes')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, IconData icon, String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(19), border: Border.all(color: theme.colorScheme.outlineVariant)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(icon, color: theme.colorScheme.primary), const SizedBox(width: 9), Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900))]), const SizedBox(height: 14), ...children]));
  }

  Widget _field(TextEditingController controller, String label, {IconData? icon, int maxLines = 1, TextInputType? keyboard}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: controller, maxLines: maxLines, keyboardType: keyboard, decoration: InputDecoration(labelText: label, prefixIcon: icon == null ? null : Icon(icon, size: 20), border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)), alignLabelWithHint: maxLines > 1)));

  Widget _readOnlyFact(BuildContext context, String label, String value) => Padding(padding: const EdgeInsets.only(bottom: 10), child: InputDecorator(decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), child: Text(value, style: Theme.of(context).textTheme.bodyMedium)));
}
