import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet. Replaced by a fake in tests.
abstract class Sharer {
  Future<void> shareText(String text, {String? subject});
}

class SystemSharer implements Sharer {
  @override
  Future<void> shareText(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }
}

final sharerProvider = Provider<Sharer>((ref) => SystemSharer());
