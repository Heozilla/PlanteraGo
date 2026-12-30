import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';

/// Opens web pages outside the app. Replaced by a fake in tests.
abstract class LinkOpener {
  Future<bool> open(Uri uri);
}

class BrowserLinkOpener implements LinkOpener {
  @override
  Future<bool> open(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
}

final linkOpenerProvider = Provider<LinkOpener>((ref) => BrowserLinkOpener());

Future<void> openPublicPage(BuildContext context, WidgetRef ref, String path) async {
  final url = Uri.parse('$publicWebUrl$path');
  try {
    if (await ref.read(linkOpenerProvider).open(url)) return;
  } on Exception {
    // Show the address when the device has no browser.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không mở được $url')));
  }
}
