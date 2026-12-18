import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/links.dart';
import 'package:planterago/core/update/update_check.dart';

AppUpdateInfo _info({
  UpdateAvailability availability = UpdateAvailability.updateAvailable,
  bool flexible = true,
  bool immediate = false,
  InstallStatus installStatus = InstallStatus.unknown,
}) => AppUpdateInfo(
  updateAvailability: availability,
  immediateUpdateAllowed: immediate,
  immediateAllowedPreconditions: null,
  flexibleUpdateAllowed: flexible,
  flexibleAllowedPreconditions: null,
  availableVersionCode: 99,
  installStatus: installStatus,
  packageName: 'com.planterago.app',
  clientVersionStalenessDays: null,
  updatePriority: 0,
);

class FakeUpdateClient implements AppUpdateClient {
  FakeUpdateClient(this.info);

  final AppUpdateInfo? info;
  AppUpdateResult flexibleResult = AppUpdateResult.success;
  AppUpdateResult immediateResult = AppUpdateResult.success;
  final calls = <String>[];

  @override
  Future<AppUpdateInfo?> check() async {
    calls.add('check');
    return info;
  }

  @override
  Future<AppUpdateResult> startFlexible() async {
    calls.add('startFlexible');
    return flexibleResult;
  }

  @override
  Future<AppUpdateResult> performImmediate() async {
    calls.add('performImmediate');
    return immediateResult;
  }

  @override
  Future<void> completeFlexible() async {
    calls.add('completeFlexible');
  }
}

class FakeLinkOpener implements LinkOpener {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

Future<(FakeUpdateClient, FakeLinkOpener)> _pumpUpdateCheck(
  WidgetTester tester, {
  AppUpdateInfo? info,
  AppUpdateResult flexibleResult = AppUpdateResult.success,
}) async {
  final client = FakeUpdateClient(info)..flexibleResult = flexibleResult;
  final links = FakeLinkOpener();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appUpdateClientProvider.overrideWithValue(client),
        linkOpenerProvider.overrideWithValue(links),
      ],
      child: const MaterialApp(
        home: Scaffold(body: UpdateCheck(child: SizedBox.expand())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (client, links);
}

void main() {
  testWidgets('no_dialog_when_up_to_date', (tester) async {
    await _pumpUpdateCheck(
      tester,
      info: _info(availability: UpdateAvailability.updateNotAvailable),
    );
    expect(find.byKey(const Key('update.dialog')), findsNothing);
  });

  testWidgets('shows_vietnamese_dialog_and_starts_flexible_update_then_offers_restart', (
    tester,
  ) async {
    final (client, links) = await _pumpUpdateCheck(tester, info: _info());

    expect(find.byKey(const Key('update.dialog')), findsOneWidget);
    expect(find.text('Đã có phiên bản mới!'), findsOneWidget);
    expect(find.text('Để sau'), findsOneWidget);
    expect(find.text('Cập nhật ngay'), findsOneWidget);

    await tester.tap(find.byKey(const Key('update.now')));
    await tester.pumpAndSettle();

    expect(client.calls, ['check', 'startFlexible']);
    expect(links.opened, isEmpty);
    expect(
      find.text('Đã tải xong bản cập nhật mới! Khởi động lại để trải nghiệm ngay nhé.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('update.restart')));
    await tester.pumpAndSettle();
    expect(client.calls, ['check', 'startFlexible', 'completeFlexible']);
  });

  testWidgets('later_button_dismisses_without_starting_update', (tester) async {
    final (client, links) = await _pumpUpdateCheck(tester, info: _info());

    await tester.tap(find.byKey(const Key('update.later')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('update.dialog')), findsNothing);
    expect(client.calls, ['check']);
    expect(links.opened, isEmpty);
  });

  testWidgets('falls_back_to_play_store_when_in_app_update_fails', (tester) async {
    final (client, links) = await _pumpUpdateCheck(
      tester,
      info: _info(),
      flexibleResult: AppUpdateResult.inAppUpdateFailed,
    );

    await tester.tap(find.byKey(const Key('update.now')));
    await tester.pumpAndSettle();

    expect(client.calls, ['check', 'startFlexible']);
    expect(links.opened, [playStoreUri]);
  });

  testWidgets('downloaded_update_offers_restart_immediately_without_dialog', (tester) async {
    final (client, _) = await _pumpUpdateCheck(
      tester,
      info: _info(
        availability: UpdateAvailability.developerTriggeredUpdateInProgress,
        installStatus: InstallStatus.downloaded,
      ),
    );

    expect(find.byKey(const Key('update.dialog')), findsNothing);
    expect(
      find.text('Đã tải xong bản cập nhật mới! Khởi động lại để trải nghiệm ngay nhé.'),
      findsOneWidget,
    );
    expect(client.calls, ['check']);
  });
}
