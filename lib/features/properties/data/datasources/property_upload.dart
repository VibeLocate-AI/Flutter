import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/localization/locale_manager.dart';
import '../../../../core/network/api_client.dart';

Future<Map<String, dynamic>> uploadProperty({
  required Map<String, String> fields,
  required Uint8List cover,
  required List<Uint8List> photos,
}) async {
  final ar = LocaleManager.instance.isArabic;
  final coverExtension = _extension(cover, ar);
  final photoExtensions = photos.map((bytes) => _extension(bytes, ar)).toList();
  final response = await ApiClient.multipart(ApiEndpoints.properties, (
    request,
  ) async {
    request.fields.addAll(fields);
    request.files.add(
      http.MultipartFile.fromBytes(
        'cover_image',
        cover,
        filename: 'cover.$coverExtension',
      ),
    );
    for (var i = 0; i < photos.length; i++) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'gallery_images[]',
          photos[i],
          filename: 'photo_${i + 1}.${photoExtensions[i]}',
        ),
      );
    }
  });

  if (response['success'] != true) {
    throw ServerException(
      ar
          ? 'ما وصل تأكيد من السيرفر. افحص قائمة عقاراتك قبل إعادة الإرسال.'
          : 'The server did not confirm submission. Check My Properties before retrying.',
    );
  }
  return response;
}

String _extension(Uint8List bytes, bool ar) {
  if (bytes.length > 10 * 1024 * 1024) {
    throw ValidationException(
      ar
          ? 'حجم كل صورة لازم يكون ١٠ ميغابايت أو أقل.'
          : 'Each photo must be 10 MB or smaller.',
    );
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      String.fromCharCodes(bytes.sublist(1, 4)) == 'PNG') {
    return 'png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }
  throw ValidationException(
    ar ? 'اختار صور JPG أو PNG أو WebP.' : 'Choose JPG, PNG, or WebP photos.',
  );
}
