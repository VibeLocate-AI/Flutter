import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../core/network/api_client.dart';

abstract class AiSearchRemoteDataSource {
  Future<Map<String, dynamic>> search(
    String query, {
    required Future<void> abortTrigger,
    String? language,
  });
}

class AiSearchRemoteDataSourceImpl implements AiSearchRemoteDataSource {
  const AiSearchRemoteDataSourceImpl();

  @override
  Future<Map<String, dynamic>> search(
    String query, {
    required Future<void> abortTrigger,
    String? language,
  }) {
    return ApiClient.post(
      ApiEndpoints.aiContextualSearch,
      abortTrigger: abortTrigger,
      timeout: const Duration(seconds: 90),
      body: {
        'query': query.trim(),
        'language': language ?? (LocaleManager.instance.isArabic ? 'ar' : 'en'),
      },
    );
  }
}
