import 'package:get/get.dart';

import 'data/datasources/agent_remote_data_source.dart';
import '../../core/storage/token_storage.dart';
import 'data/models/agent_property.dart';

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
  final hasLoaded = false.obs;

  String? _accountKey;

  Future<void> load() async {
    if (isLoading.value) return;
    final accountKey = (await TokenStorage.getEmail() ?? '').trim().toLowerCase();
    if (_accountKey != accountKey) {
      // Never show a previous agent's cached records after switching accounts.
      _accountKey = accountKey;
      pending.clear();
      approved.clear();
      rejected.clear();
      pois.clear();
      hasLoaded.value = false;
    }
    isLoading.value = true;
    error.value = null;
    try {
      final response = await Future.wait<dynamic>([
        dataSource.getProperties('pending'),
        dataSource.getProperties('approved'),
        dataSource.getProperties('rejected'),
        dataSource.getPois(),
      ]);
      // Every displayed row and badge count comes from the Laravel API.
      pending.assignAll(response[0] as List<AgentProperty>);
      approved.assignAll(response[1] as List<AgentProperty>);
      rejected.assignAll(response[2] as List<AgentProperty>);
      pois.assignAll(response[3] as List<Map<String, dynamic>>);
      hasLoaded.value = true;
    } catch (errorValue) {
      error.value = errorValue.toString().replaceFirst('Exception: ', '');
      // We cannot claim the lists are live if the network refresh failed.
      pending.clear();
      approved.clear();
      rejected.clear();
      pois.clear();
      hasLoaded.value = false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> createPoi(Map<String, dynamic> body) async {
    await dataSource.createPoi(body);
    await load();
  }

  Future<void> updatePoi(
    int id,
    Map<String, dynamic> body,
  ) async {
    await dataSource.updatePoi(id, body);
    await load();
  }

  Future<void> deletePoi(int id) async {
    await dataSource.deletePoi(id);
    pois.removeWhere((poi) {
      final poiId = int.tryParse((poi['id'] ?? poi['osm_id'] ?? '').toString());
      return poiId == id;
    });
    pois.refresh();
  }

  Future<void> submitLicense() => dataSource.submitLicense();

  Future<void> approve(int id) async {
    await dataSource.approveProperty(id);
    await load();
  }

  Future<void> reject(int id, {String? reason}) async {
    await dataSource.rejectProperty(id, reason: reason);
    await load();
  }
}
