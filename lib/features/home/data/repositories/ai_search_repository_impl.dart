import '../../domain/repositories/ai_search_repository.dart';
import '../datasources/ai_search_remote_data_source.dart';
import '../models/ai_search_response_model.dart';

class AiSearchRepositoryImpl implements AiSearchRepository {
  const AiSearchRepositoryImpl({required this.remoteDataSource});

  final AiSearchRemoteDataSource remoteDataSource;

  @override
  Future<AiSearchResponseModel> search(
    String query, {
    required Future<void> abortTrigger,
    String? language,
  }) async {
    final response = await remoteDataSource.search(
      query,
      abortTrigger: abortTrigger,
      language: language,
    );

    // The Laravel endpoint returns the AI understanding and properties at
    // the top level. This also accepts a future {data: {...}} envelope.
    final data = response['data'] is Map<String, dynamic>
        ? response['data'] as Map<String, dynamic>
        : response;

    return AiSearchResponseModel.fromJson(data);
  }
}
