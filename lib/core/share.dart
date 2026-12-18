import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet. Replaced by a fake in tests.
abstract class Sharer {
  Future<void> shareText(String text, {String? subject});

  /// Shares a generated file (e.g. a PDF) so the user can save it or send it on.
  Future<void> shareFile(Uint8List bytes, {required String name, required String mimeType});
}

class SystemSharer implements Sharer {
  @override
  Future<void> shareText(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }

  @override
  Future<void> shareFile(Uint8List bytes, {required String name, required String mimeType}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: name)],
        fileNameOverrides: [name],
        subject: name,
      ),
    );
  }
}

final sharerProvider = Provider<Sharer>((ref) => SystemSharer());
