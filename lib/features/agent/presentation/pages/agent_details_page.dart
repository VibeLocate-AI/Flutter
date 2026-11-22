import 'package:flutter/material.dart';

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/no_internet_view.dart';

class AgentDetailsPage extends StatefulWidget {
  const AgentDetailsPage({super.key, required this.agentId});
  final int agentId;

  @override
  State<AgentDetailsPage> createState() => _AgentDetailsPageState();
}

class _AgentDetailsPageState extends State<AgentDetailsPage> {
  bool _loading = true;
  bool _offline = false;
  String? _error;
  Map<String, dynamic>? _agent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; _offline = false; });
    try {
      final response = await ApiClient.get(ApiEndpoints.topAgentDetails(
        LocaleManager.instance.languageCode, widget.agentId));
      dynamic source = response;
      for (var i = 0; i < 4 && source is Map; i++) {
        final nested = source['agent'] ?? source['data'] ?? source['user'] ?? source['result'];
        if (nested is! Map) break;
        source = nested;
      }
      if (source is! Map) throw const FormatException('Agent details are unavailable.');
      final result = source.map((key, value) => MapEntry(key.toString(), value));
      if (!mounted) return;
      setState(() => _agent = result);
    } on NetworkException catch (error) {
      if (!mounted) return;
      setState(() { _offline = true; _error = error.message; _agent = null; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString().replaceFirst('Exception: ', ''); _agent = null; });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _dataField(BuildContext context, String label, dynamic value) {
    if (value == null || value.toString().trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 5),
          Text(value.toString(), style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = LocaleManager.instance.isArabic;
    final agent = _agent;
    final nestedAgency = agent?['agency'];
    final agency = nestedAgency is Map ? nestedAgency : const <String, dynamic>{};
    final fields = <(String, dynamic)>[
      (ar ? 'الاسم' : 'Name', agent?['full_name'] ?? agent?['name']),
      (ar ? 'رقم الهاتف' : 'Phone', agent?['phone']),
      (ar ? 'البريد الإلكتروني' : 'Email', agent?['email']),
      (ar ? 'الشركة' : 'Agency', agency['name'] ?? agent?['agency_name']),
      (ar ? 'نبذة' : 'About', agent?['bio'] ?? agent?['description']),
      (ar ? 'رقم الترخيص' : 'License number', agent?['license_number']),
    ];
    final known = fields.where((entry) => entry.$2 != null &&
        entry.$2.toString().trim().isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'تفاصيل الوكيل' : 'Agent Details')),
      body: _loading ? const Center(child: CircularProgressIndicator())
          : _offline ? NoInternetView(onRetry: _load)
          : _error != null ? Center(child: Padding(
              padding: const EdgeInsets.all(24), child: Column(
                mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(ar ? 'إعادة المحاولة' : 'Retry')),
                ])))
          : ListView(padding: const EdgeInsets.all(20), children: [
              if (known.isEmpty) Text(ar ? 'لا توجد تفاصيل إضافية من السيرفر.'
                  : 'The server has not provided additional agent details.'),
              for (final field in known) _dataField(context, field.$1, field.$2),
            ]),
    );
  }
}
