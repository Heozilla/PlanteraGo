import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_client.dart';
import '../api/api_error.dart';

/// Longest edge and JPEG quality the picker scales photos to before upload.
const maxImageEdge = 1600.0;
const imageQuality = 85;
const maxUploadBytes = 2000000;

/// Lets the user pick a photo, already scaled down and compressed by the picker.
/// Returns null when the user cancels.
Future<XFile?> pickPhoto({ImageSource source = ImageSource.gallery}) => ImagePicker().pickImage(
  source: source,
  maxWidth: maxImageEdge,
  maxHeight: maxImageEdge,
  imageQuality: imageQuality,
);

final galleryPickerProvider = Provider<Future<XFile?> Function()>((ref) => pickPhoto);

String? contentTypeFor(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  return null;
}

/// Uploads images straight to storage with a presigned URL from the backend.
class ImageUploader {
  ImageUploader(this._api, this._storage);

  final Dio _api;

  /// Plain client for the storage host: no API base URL and no auth header.
  final Dio _storage;

  /// Uploads [file] for [purpose] (`avatar` or `trip_cover`) and returns its storage key,
  /// to send with the profile or trip. Throws [ApiError].
  Future<String> upload(XFile file, {required String purpose}) async {
    final contentType = contentTypeFor(file.name) ?? file.mimeType;
    if (contentType == null ||
        !const {'image/jpeg', 'image/png', 'image/webp'}.contains(contentType)) {
      throw const ApiError(
        code: 'unsupported_media_type',
        message: 'Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP',
      );
    }
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      throw const ApiError(
        code: 'photo_unavailable',
        message: 'Không đọc được ảnh. Hãy chọn lại ảnh.',
      );
    }
    if (bytes.length > maxUploadBytes) {
      throw const ApiError(code: 'file_too_large', message: 'Ảnh quá lớn, tối đa 2 MB');
    }
    final target = await apiCall(() async {
      final response = await _api.post<Map<String, dynamic>>(
        '/media/upload-url',
        data: {'purpose': purpose, 'content_type': contentType, 'size': bytes.length},
      );
      return response.data!;
    });
    await apiCall(
      () => _storage.put<void>(
        target['upload_url'] as String,
        data: Stream.fromIterable([bytes]),
        options: Options(
          headers: {
            Headers.contentTypeHeader: contentType,
            Headers.contentLengthHeader: bytes.length,
          },
        ),
      ),
    );
    return target['key'] as String;
  }

  /// Best effort: deletes journal photos uploaded for a post that was then abandoned (the server
  /// keeps any a post still uses). Errors are ignored.
  Future<void> discard(List<String> keys) async {
    if (keys.isEmpty) return;
    try {
      await _api.post<void>('/media/discard', data: {'keys': keys});
    } on Object {
      // Leftover files only cost storage.
    }
  }
}

final imageUploaderProvider = Provider<ImageUploader>((ref) {
  final storage = Dio(BaseOptions(sendTimeout: const Duration(seconds: 60)));
  final adapter = ref.watch(httpAdapterProvider);
  if (adapter != null) storage.httpClientAdapter = adapter;
  return ImageUploader(ref.watch(apiClientProvider), storage);
});
