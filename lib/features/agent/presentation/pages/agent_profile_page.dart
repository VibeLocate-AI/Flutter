import 'package:flutter/material.dart';

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../core/widgets/no_internet_view.dart';
import '../../../profile/data/models/profile_model.dart';

class AgentProfilePage extends StatefulWidget {
  const AgentProfilePage({super.key});
  @override
  State<AgentProfilePage> createState() => _AgentProfilePageState();
}

class _AgentProfilePageState extends State<AgentProfilePage> {
  ProfileModel? _profile;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; _offline = false; });
    try {
      final json = await ApiClient.get(ApiEndpoints.profile, authenticated: true);
      if (!mounted) return;
      setState(() => _profile = ProfileModel.fromJson(json));
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() { _offline = true; _error = e.message; _profile = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _profile = null; });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _field(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 11),
      child: Padding(padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 5),
          Text(value, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
        ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = LocaleManager.instance.isArabic;
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'الملف الشخصي للوكيل' : 'Agent Profile'),
        actions: [IconButton(onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded))]),
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _offline ? NoInternetView(onRetry: _load)
        : _error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min,
            children: [Text(_error!), TextButton(onPressed: _load,
              child: Text(ar ? 'إعادة المحاولة' : 'Retry'))]))
        : profile == null ? Center(child: Text(ar ? 'لا توجد بيانات' : 'No profile data'))
        : ListView(padding: const EdgeInsets.all(18), children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(children: [
                const Icon(Icons.real_estate_agent_rounded, size: 36),
                const SizedBox(width: 13),
                Expanded(child: Text(profile.fullName.isEmpty ?
                  (ar ? 'بيانات الوكيل' : 'Agent details') : profile.fullName,
                  style: Theme.of(context).textTheme.titleLarge)),
              ]),
            ),
            const SizedBox(height: 16),
            _field(ar ? 'البريد الإلكتروني' : 'Email', profile.email),
            _field(ar ? 'الهاتف' : 'Phone', profile.phone),
            _field(ar ? 'المدينة' : 'City', profile.city),
            _field(ar ? 'الدولة' : 'Country', profile.country),
            _field(ar ? 'نبذة' : 'Bio', profile.bio),
          ]),
    );
  }
}
