import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Runs integration_test/ through `flutter drive` and saves screenshots to
/// build/e2e_screenshots/.
Future<void> main() => integrationDriver(
  onScreenshot: (name, bytes, [args]) async {
    final file = File('build/e2e_screenshots/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
    return true;
  },
);
