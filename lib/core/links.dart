import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens web pages outside the app. Replaced by a fake in tests.
abstract class LinkOpener {
  Future<bool> open(Uri uri);
}

class BrowserLinkOpener implements LinkOpener {
  @override
  Future<bool> open(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
}

final linkOpenerProvider = Provider<LinkOpener>((ref) => BrowserLinkOpener());
