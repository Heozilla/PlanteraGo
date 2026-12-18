import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';

import '../links.dart';
import '../theme/app_colors.dart';

final playStoreUri = Uri.parse('https://play.google.com/store/apps/details?id=com.planterago.app');

/// Wraps Google Play's in-app update API so it can be faked in widget tests.
abstract class AppUpdateClient {
  Future<AppUpdateInfo?> check();
  Future<AppUpdateResult> startFlexible();
  Future<AppUpdateResult> performImmediate();
  Future<void> completeFlexible();
}

class PlayAppUpdateClient implements AppUpdateClient {
  const PlayAppUpdateClient();

  @override
  Future<AppUpdateInfo?> check() async {
    if (!Platform.isAndroid) return null;
    try {
      return await InAppUpdate.checkForUpdate();
    } on Object {
      return null;
    }
  }

  @override
  Future<AppUpdateResult> startFlexible() => InAppUpdate.startFlexibleUpdate();

  @override
  Future<AppUpdateResult> performImmediate() => InAppUpdate.performImmediateUpdate();

  @override
  Future<void> completeFlexible() => InAppUpdate.completeFlexibleUpdate();
}

final appUpdateClientProvider = Provider<AppUpdateClient>((ref) => const PlayAppUpdateClient());

class _UpdateCheckedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markChecked() => state = true;
}

final _updateCheckedProvider = NotifierProvider<_UpdateCheckedNotifier, bool>(
  _UpdateCheckedNotifier.new,
);

/// Checks Google Play once per launch for a newer version. When an update is ready, shows a
/// friendly Vietnamese prompt before starting Play's update flow, falling back to the Play Store
/// listing if the in-app flow fails.
class UpdateCheck extends ConsumerStatefulWidget {
  const UpdateCheck({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends ConsumerState<UpdateCheck> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runOnce());
  }

  Future<void> _runOnce() async {
    if (!mounted || ref.read(_updateCheckedProvider)) return;
    ref.read(_updateCheckedProvider.notifier).markChecked();
    await _check();
  }

  Future<void> _check() async {
    final client = ref.read(appUpdateClientProvider);
    final info = await client.check();
    if (info == null || !mounted) return;

    if (info.installStatus == InstallStatus.downloaded) {
      _offerRestart();
      return;
    }
    if (info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress) {
      if (info.immediateUpdateAllowed) {
        try {
          await client.performImmediate();
        } on Object {
          // Ignore resume errors; next launch can retry.
        }
      }
      return;
    }
    if (info.updateAvailability != UpdateAvailability.updateAvailable) return;

    final accepted = await _showUpdateDialog();
    if (accepted != true || !mounted) return;

    await _startUpdate(client, info);
  }

  Future<void> _startUpdate(AppUpdateClient client, AppUpdateInfo info) async {
    Future<void> runFlow(Future<AppUpdateResult> Function() action) async {
      try {
        final result = await action();
        if (!mounted) return;
        if (result == AppUpdateResult.inAppUpdateFailed) {
          await _openPlayStore();
        } else if (result == AppUpdateResult.success && info.flexibleUpdateAllowed) {
          _offerRestart();
        }
      } on Object {
        if (mounted) await _openPlayStore();
      }
    }

    if (info.flexibleUpdateAllowed) {
      await runFlow(client.startFlexible);
    } else if (info.immediateUpdateAllowed) {
      await runFlow(client.performImmediate);
    } else {
      await _openPlayStore();
    }
  }

  Future<bool?> _showUpdateDialog() => showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      key: const Key('update.dialog'),
      icon: Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle),
          child: const Icon(Icons.system_update_rounded, size: 28, color: AppColors.blue),
        ),
      ),
      title: const Text(
        'Đã có phiên bản mới!',
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: const Text(
        'PlanteraGo vừa có bản cập nhật mới với nhiều cải tiến và sửa lỗi. '
        'Hãy cập nhật ngay để có trải nghiệm mượt mà và tuyệt vời hơn nhé!',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.textSecondary, height: 1.45),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        TextButton(
          key: const Key('update.later'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Để sau'),
        ),
        FilledButton(
          key: const Key('update.now'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Cập nhật ngay'),
        ),
      ],
    ),
  );

  void _offerRestart() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Đã tải xong bản cập nhật mới! Khởi động lại để trải nghiệm ngay nhé.'),
        duration: const Duration(days: 1),
        action: SnackBarAction(
          key: const Key('update.restart'),
          label: 'Khởi động lại',
          onPressed: () => ref.read(appUpdateClientProvider).completeFlexible().catchError((_) {}),
        ),
      ),
    );
  }

  Future<void> _openPlayStore() => ref.read(linkOpenerProvider).open(playStoreUri);

  @override
  Widget build(BuildContext context) => widget.child;
}
