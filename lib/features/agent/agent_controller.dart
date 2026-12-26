import 'package:get/get.dart';

import 'data/datasources/agent_remote_data_source.dart';
import '../../core/storage/token_storage.dart';
import '../../core/errors/exceptions.dart';
import '../../core/localization/locale_manager.dart';
import 'data/models/agent_property.dart';

enum AgentDataSection { pending, approved, rejected, places }

class AgentController extends GetxController {
  AgentController({AgentRemoteDataSource? dataSource})
    : dataSource = dataSource ?? AgentRemoteDataSource();

  final AgentRemoteDataSource dataSource;

  final pending = <AgentProperty>[].obs;
  final approved = <AgentProperty>[].obs;
  final rejected = <AgentProperty>[].obs;
  final pois = <Map<String, dynamic>>[].obs;

  final isLoading = false.obs;
  final error = RxnString();
  final offline = false.obs;
  final hasLoaded = false.obs;

  static const propertySections = [
    AgentDataSection.pending,
    AgentDataSection.approved,
    AgentDataSection.rejected,
  ];

  final totals = <AgentDataSection, int>{}.obs;
  final more = <AgentDataSection>{}.obs;
  final loadingSections = <AgentDataSection>{}.obs;
  final _nextPage = <AgentDataSection, int>{};

  final completed = <AgentDataSection>{}.obs;
  final _failedPages = <AgentDataSection, int>{};
  final sectionErrors = <AgentDataSection, String>{}.obs;
  final _inFlight = <AgentDataSection, Future<void>>{};
  final _loadedAt = <AgentDataSection, DateTime>{};
  String? _accountKey;
  int _generation = 0;

  Future<void> load({
    Iterable<AgentDataSection> sections = AgentDataSection.values,
    bool force = true,
  }) async {
    final userId = await TokenStorage.getUserId();
    final email = await TokenStorage.getEmail();
    final accountKey =
        userId?.toString() ??
        email?.trim().toLowerCase() ??
        await TokenStorage.getAccessToken();
    if (_accountKey != accountKey) {
      _generation++;
      _accountKey = accountKey;
      _inFlight.clear();
      _loadedAt.clear();
      completed.clear();
      totals.clear();
      more.clear();
      loadingSections.clear();
      _nextPage.clear();
      sectionErrors.clear();
      _failedPages.clear();
      pending.clear();
      approved.clear();
      rejected.clear();
      pois.clear();
      hasLoaded.value = false;
      error.value = null;
      offline.value = false;
    }

    await Future.wait([
      for (final section in sections)
        if (force ||
            !_loadedAt.containsKey(section) ||
            DateTime.now().difference(_loadedAt[section]!) >=
                const Duration(minutes: 2))
          _inFlight.putIfAbsent(
            section,
            () => _loadSection(section, _generation, 1),
          ),
    ]);
  }

  Future<void> loadMore(AgentDataSection section) async {
    if (!more.contains(section) || _inFlight.containsKey(section)) return;
    await _inFlight.putIfAbsent(
      section,
      () => _loadSection(section, _generation, _nextPage[section]!),
    );
  }

  Future<void> retry(AgentDataSection section) {
    return (_failedPages[section] ?? 1) > 1
        ? loadMore(section)
        : load(sections: [section]);
  }

  void _storePage<T>(
    RxList<T> target,
    List<T> items,
    int page,
    Object? Function(T) id,
  ) {
    if (page == 1) {
      target.assignAll(items);
      return;
    }
    final seen = target.map(id).toSet();
    target.addAll(items.where((item) => seen.add(id(item))));
  }

  Future<void> _loadSection(
    AgentDataSection section,
    int generation,
    int page,
  ) async {
    isLoading.value = true;
    loadingSections.add(section);
    sectionErrors.remove(section);
    error.value = sectionErrors.values.firstOrNull;
    try {
      final bool hasMore;
      final int? total;
      if (section == AgentDataSection.places) {
        final result = await dataSource.getPois(page: page);
        if (generation != _generation) return;
        _storePage(
          pois,
          result.items,
          page,
          (item) => item['id'] ?? item['osm_id'],
        );
        hasMore = result.hasMore;
        total = result.total;
      } else {
        final result = await dataSource.getProperties(section.name, page: page);
        if (generation != _generation) return;
        final target = switch (section) {
          AgentDataSection.pending => pending,
          AgentDataSection.approved => approved,
          AgentDataSection.rejected => rejected,
          AgentDataSection.places => throw StateError(
            'Expected a listing section',
          ),
        };
        _storePage(target, result.items, page, (item) => item.id);
        hasMore = result.hasMore;
        total = result.total;
      }
      if (total != null) {
        totals[section] = total;
      } else {
        totals.remove(section);
      }
      if (hasMore) {
        more.add(section);
        _nextPage[section] = page + 1;
      } else {
        more.remove(section);
        _nextPage.remove(section);
      }
      _failedPages.remove(section);
      _loadedAt[section] = DateTime.now();
      completed.add(section);
      hasLoaded.value = true;
      offline.value = false;
    } catch (failure) {
      if (generation != _generation) return;
      offline.value = failure is NetworkException && completed.isEmpty;
      final ar = LocaleManager.instance.isArabic;
      _failedPages[section] = page;
      sectionErrors[section] = switch (failure) {
        UnauthorizedException() =>
          ar
              ? 'انتهت الجلسة. سجّلي دخولك كوكيل مرة ثانية.'
              : 'Session expired. Sign in again as an agent.',
        NetworkException() =>
          ar
              ? 'انقطع الاتصال أثناء تحميل هذا القسم.'
              : 'Connection lost while loading this section.',
        ServerException() => failure.message,
        ApiException(message: 'Agency is not active yet') =>
          ar
              ? 'الوكالة لسه قيد التفعيل.'
              : 'Your agency is pending activation.',
        ApiException(message: 'Agent is not assigned to an agency') =>
          ar
              ? 'حسابك لسه مش مرتبط بوكالة.'
              : 'Your account is not linked to an agency.',
        _ => ar ? 'تعذّر تحميل هذا القسم.' : 'Could not load this section.',
      };
    } finally {
      if (generation == _generation) {
        _inFlight.remove(section);
        loadingSections.remove(section);
        error.value = sectionErrors.values.firstOrNull;
        isLoading.value = _inFlight.isNotEmpty;
      }
    }
  }

  Future<void> _refreshAfterWrite(Iterable<AgentDataSection> sections) async {
    await Future.wait([
      for (final section in sections)
        if (_inFlight[section] case final pending?) pending,
    ]);
    await load(sections: sections);
  }

  Future<void> createPoi(Map<String, dynamic> body) async {
    await dataSource.createPoi(body);
    await _refreshAfterWrite(const [AgentDataSection.places]);
  }

  Future<void> updatePoi(int id, Map<String, dynamic> body) async {
    await dataSource.updatePoi(id, body);
    await _refreshAfterWrite(const [AgentDataSection.places]);
  }

  Future<void> deletePoi(int id) async {
    await dataSource.deletePoi(id);
    await _refreshAfterWrite(const [AgentDataSection.places]);
  }

  Future<void> _refreshListingsAfterModeration() async {
    final sections = propertySections
        .where(
          (section) =>
              section == AgentDataSection.pending ||
              completed.contains(section),
        )
        .toList();
    for (final section in propertySections) {
      _loadedAt.remove(section);
    }
    await _refreshAfterWrite(sections);
  }

  Future<void> approve(int id) async {
    await dataSource.approveProperty(id);
    await _refreshListingsAfterModeration();
  }

  Future<void> reject(int id, {String? reason}) async {
    await dataSource.rejectProperty(id, reason: reason);
    await _refreshListingsAfterModeration();
  }
}
