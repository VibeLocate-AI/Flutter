import 'package:image_picker/image_picker.dart';

import 'package:http/http.dart' as http;

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';

abstract class ProfileRemoteDataSource {
  Future<Map<String, dynamic>> getProfile();

  Future<Map<String, dynamic>> updateProfile(
      Map<String, dynamic> body,
      );

  Future<Map<String, dynamic>> completeProfile(
      Map<String, dynamic> body,
      );

  Future<Map<String, dynamic>> uploadAvatar(
      XFile image,
      );

  Future<Map<String, dynamic>> updateLocation({
    required double latitude,
    required double longitude,
  });
}

class ProfileRemoteDataSourceImpl
    implements ProfileRemoteDataSource {
  const ProfileRemoteDataSourceImpl();

  @override
  Future<Map<String, dynamic>> getProfile() {
    return ApiClient.get(
      ApiEndpoints.profile,
      authenticated: true,
    );
  }

  @override
  Future<Map<String, dynamic>> updateProfile(
      Map<String, dynamic> body,
      ) {
    return ApiClient.put(
      ApiEndpoints.profile,
      authenticated: true,
      body: body,
    );
  }

  @override
  Future<Map<String, dynamic>> completeProfile(
      Map<String, dynamic> body,
      ) {
    return ApiClient.post(
      ApiEndpoints.completeProfile,
      authenticated: true,
      body: body,
    );
  }

  @override
  Future<Map<String, dynamic>> updateLocation({
    required double latitude,
    required double longitude,
  }) {
    return ApiClient.put(
      ApiEndpoints.profile,
      authenticated: true,
      body: {
        'latitude': latitude,
        'longitude': longitude,
      },
    );
  }

  @override
  Future<Map<String, dynamic>> uploadAvatar(
      XFile image,
      ) async {
    final bytes = await image.readAsBytes();
    return ApiClient.multipart(ApiEndpoints.profileAvatar, (request) async {
      request.files.add(http.MultipartFile.fromBytes('avatar', bytes, filename: image.name));
    });
  }
}
