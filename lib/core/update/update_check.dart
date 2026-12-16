import 'dart:io';

import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';

/// Asks Google Play, once per launch, whether a newer version is out. If so, Play shows its own
/// "update available" prompt; the download runs in the background and a snackbar offers to
/// restart into the new version. Does nothing outside Android builds installed from Play
/// (debug builds, sideloaded APKs, tests): Play answers with an error, which is ignored.
class UpdateCheck extends StatefulWidget {
  const UpdateCheck({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  static bool _checked = false;

  @override
  void initState() {
    super.initState();
    if (!_checked && Platform.isAndroid) {
      _checked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability != UpdateAvailability.updateAvailable) return;
      if (info.flexibleUpdateAllowed) {
        final result = await InAppUpdate.startFlexibleUpdate();
        if (result == AppUpdateResult.success && mounted) _offerRestart();
      } else if (info.immediateUpdateAllowed) {
        await InAppUpdate.performImmediateUpdate();
      }
    } on Object {
      // Not installed from Play, no network, or the user said no: try again next launch.
    }
  }

  void _offerRestart() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Đã tải xong bản cập nhật mới'),
        duration: const Duration(days: 1),
        action: SnackBarAction(
          label: 'Khởi động lại',
          onPressed: () => InAppUpdate.completeFlexibleUpdate().catchError((_) {}),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
