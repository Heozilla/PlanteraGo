import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:image_picker/image_picker.dart';
import 'package:planterago/core/media/upload_image.dart';

class FakePhotos implements ImageUploader {
  final uploads = <String>[];

  List<Override> get overrides => [
    galleryPickerProvider.overrideWithValue(() async => XFile('assets/images/logo_mark.png')),
    imageUploaderProvider.overrideWithValue(this),
  ];

  @override
  Future<String> upload(XFile file, {required String purpose}) async {
    uploads.add(purpose);
    return '$purpose/${uploads.length}.png';
  }

  @override
  Future<void> discard(List<String> keys) async {}
}
