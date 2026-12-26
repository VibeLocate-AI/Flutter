import 'package:flutter/material.dart';

import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/no_internet_view.dart';
import '../widgets/agent_access.dart';

class AgentOnboardingStatusPage extends StatelessWidget {
  const AgentOnboardingStatusPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const AgentAccess(child: _OnboardingStatus());
}

class _OnboardingStatus extends StatefulWidget {
  const _OnboardingStatus();

  @override
  State<_OnboardingStatus> createState() => _OnboardingStatusState();
}

class _OnboardingStatusState extends State<_OnboardingStatus> {
  late var _request = _fetch();

  Future<Map<String, dynamic>> _fetch() =>
      ApiClient.get('/api/agent/onboarding/status', authenticated: true);

  Future<void> _retry() async {
    final request = _fetch();
    setState(() => _request = request);
    try {
      await request;
    } catch (_) {
      // The builder presents the request error.
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(ar ? 'حالة تفعيل الوكالة' : 'Agency onboarding status'),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.error is NetworkException) {
            return NoInternetView(onRetry: _retry);
          }
          if (snapshot.hasError) {
            return Center(
              child: OutlinedButton(
                onPressed: _retry,
                child: Text(
                  ar
                      ? 'تعذّر تحميل حالة الوكالة. حاول مجددًا'
                      : 'Could not load agency status. Retry',
                ),
              ),
            );
          }
          final payload = snapshot.data;
          final agency = payload?['agency'];
          final onboarding = payload?['onboarding'];
          final steps = onboarding is Map ? onboarding['steps'] : null;
          final status = agency is Map ? agency['status']?.toString() : null;
          final labels = {
            'account': ar ? 'الحساب' : 'Account',
            'license': ar ? 'الرخصة' : 'License',
            'expertise': ar ? 'الخبرة' : 'Expertise',
            'profile': ar ? 'الملف الشخصي' : 'Profile',
          };
          return RefreshIndicator(
            onRefresh: _retry,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (agency is Map)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.business_outlined),
                      title: Text(
                        agency['name']?.toString() ??
                            (ar ? 'الوكالة' : 'Agency'),
                      ),
                      subtitle: status == null
                          ? null
                          : Text(switch (status) {
                              'active' => ar ? 'مفعّلة' : 'Active',
                              'pending' =>
                                ar ? 'قيد التفعيل' : 'Pending activation',
                              'rejected' => ar ? 'مرفوضة' : 'Rejected',
                              _ => status,
                            }),
                    ),
                  ),
                if (steps is Map)
                  for (final entry in labels.entries)
                    if (steps[entry.key] case {'completed': final bool done})
                      ListTile(
                        leading: Icon(
                          done
                              ? Icons.check_circle_outline
                              : Icons.pending_outlined,
                        ),
                        title: Text(entry.value),
                        subtitle: Text(
                          done
                              ? (ar ? 'مكتمل' : 'Complete')
                              : (ar ? 'قيد الاستكمال' : 'Incomplete'),
                        ),
                      ),
                if (agency is! Map && steps is! Map)
                  Center(
                    child: Text(
                      ar ? 'لا توجد بيانات حالة.' : 'No status data.',
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
