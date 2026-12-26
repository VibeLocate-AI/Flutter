import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/widgets/no_internet_view.dart';
import '../../../properties/presentation/pages/add_property_page.dart';
import '../../agent_controller.dart';
import 'agent_dashboard_page.dart';
import 'agent_profile_page.dart';
import 'agent_onboarding_status_page.dart';

import '../widgets/agent_access.dart';

class AgentCenterPage extends StatelessWidget {
  const AgentCenterPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context) =>
      AgentAccess(child: _AgentCenterPageContent(embedded: embedded));
}

class _AgentCenterPageContent extends StatefulWidget {
  const _AgentCenterPageContent({required this.embedded});

  final bool embedded;

  @override
  State<_AgentCenterPageContent> createState() => _AgentCenterPageState();
}

class _AgentCenterPageState extends State<_AgentCenterPageContent> {
  late final AgentController controller;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<AgentController>()
        ? Get.find<AgentController>()
        : Get.put(AgentController(), permanent: true);
  }

  Future<void> _load({bool force = true}) =>
      controller.load(sections: AgentController.propertySections, force: force);

  Future<void> _open(Widget page, {bool refreshAfterSave = false}) async {
    final saved = await Navigator.of(
      context,
    ).push<Object?>(MaterialPageRoute(builder: (_) => page));
    if (mounted && refreshAfterSave && (saved == true || saved is Map))
      await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(_ar ? 'مساحة الوكيل' : 'Agent workspace'),
        actions: [
          Obx(
            () => IconButton(
              tooltip: _ar ? 'تحديث' : 'Refresh',
              onPressed: controller.isLoading.value ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: Obx(() {
        final loading = controller.isLoading.value;
        final loaded = controller.hasLoaded.value;
        final error = controller.error.value;
        if (!loaded && controller.offline.value) {
          return NoInternetView(onRetry: _load);
        }
        final statuses = [
          (
            AgentDataSection.pending,
            _ar ? 'قيد المراجعة' : 'Pending',
            controller.totals[AgentDataSection.pending] ??
                controller.pending.length,
          ),
          (
            AgentDataSection.approved,
            _ar ? 'مقبول' : 'Approved',
            controller.totals[AgentDataSection.approved] ??
                controller.approved.length,
          ),
          (
            AgentDataSection.rejected,
            _ar ? 'مرفوض' : 'Rejected',
            controller.totals[AgentDataSection.rejected] ??
                controller.rejected.length,
          ),
        ];
        final loadedStatuses = statuses
            .where((status) => controller.completed.contains(status.$1))
            .toList();
        return LayoutBuilder(
          builder: (context, constraints) {
            final inset = ((constraints.maxWidth - 720) / 2).clamp(
              16.0,
              double.infinity,
            );
            return RefreshIndicator.noSpinner(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(inset, 10, inset, 28),
                children: [
                  Card(
                    color: colors.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.real_estate_agent_outlined,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _ar ? 'عقارات الوكالة' : 'Agency listings',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (loading) const LinearProgressIndicator(),
                          if (loaded)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final (_, label, count) in loadedStatuses)
                                  Chip(label: Text('$label · $count')),
                              ],
                            ),
                          if (error != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              error,
                              style: TextStyle(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                            TextButton(
                              onPressed: loading ? null : _load,
                              child: Text(_ar ? 'إعادة المحاولة' : 'Retry'),
                            ),
                          ],
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => _open(
                              const AddPropertyPage(),
                              refreshAfterSave: true,
                            ),
                            icon: const Icon(Icons.add_home_work_outlined),
                            label: Text(_ar ? 'إضافة عقار' : 'Add property'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _AgentTool(
                    icon: Icons.home_work_outlined,
                    title: _ar
                        ? 'إدارة عقارات الوكالة'
                        : 'Manage agency listings',
                    onTap: () => _open(
                      const AgentDashboardPage(
                        section: AgentDashboardSection.properties,
                      ),
                    ),
                  ),
                  _AgentTool(
                    icon: Icons.place_outlined,
                    title: _ar ? 'الأماكن التابعة للوكالة' : 'Agency places',
                    onTap: () => _open(
                      const AgentDashboardPage(
                        section: AgentDashboardSection.places,
                      ),
                    ),
                  ),
                  _AgentTool(
                    icon: Icons.badge_outlined,
                    title: _ar ? 'ملف الوكيل' : 'Agent profile',
                    onTap: () => _open(const AgentProfilePage()),
                  ),
                  _AgentTool(
                    icon: Icons.fact_check_outlined,
                    title: _ar
                        ? 'حالة تفعيل الوكالة'
                        : 'Agency onboarding status',
                    onTap: () => _open(const AgentOnboardingStatusPage()),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _open(const AgentDashboardPage()),
                    icon: const Icon(Icons.dashboard_outlined),
                    label: Text(_ar ? 'عرض لوحة الوكيل' : 'View dashboard'),
                  ),
                ],
              ),
            );
          },
        );
      }),
    );
  }
}

class _AgentTool extends StatelessWidget {
  const _AgentTool({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    ),
  );
}
