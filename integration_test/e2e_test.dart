// End-to-end run against a real backend (see docs/e2e-checklist.md):
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/e2e_test.dart \
//     --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/features/itinerary/item_form_sheet.dart';
import 'package:planterago/features/itinerary/models.dart';
import 'package:planterago/features/trips/trip_form_screen.dart';
import 'package:planterago/main.dart' as app;

const password = 'matkhau123';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('two friends plan a trip together', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final emailA = 'an.$stamp@example.com';
    final emailB = 'binh.$stamp@example.com';
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day + 10);
    var shot = 0;

    Future<void> pumpFor(Duration d) async {
      final end = DateTime.now().add(d);
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> waitGone(Finder finder, {int seconds = 20}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (finder.evaluate().isNotEmpty) {
        if (DateTime.now().isAfter(end)) throw TestFailure('Still showing $finder');
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> waitFor(Finder finder, {int seconds = 20}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (finder.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) {
          // Leave a picture and the visible texts of the screen we got stuck on.
          await binding.takeScreenshot('zz-stuck');
          final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
          throw TestFailure('Timed out waiting for $finder; screen shows: $texts');
        }
        await tester.pump(const Duration(milliseconds: 200));
      }
      await pumpFor(const Duration(milliseconds: 400));
    }

    Future<void> screenshot(String name) async {
      await pumpFor(const Duration(milliseconds: 600));
      shot++;
      await binding.takeScreenshot('${shot.toString().padLeft(2, '0')}-$name');
    }

    Future<void> tap(Finder finder) async {
      // Close the soft keyboard first: on a fresh emulator it can cover the button being tapped.
      FocusManager.instance.primaryFocus?.unfocus();
      await pumpFor(const Duration(milliseconds: 500));
      await waitFor(finder);
      await tester.ensureVisible(finder.first);
      await pumpFor(const Duration(milliseconds: 300));
      await tester.tap(finder.first);
      await pumpFor(const Duration(milliseconds: 600));
    }

    Future<void> tapKey(String key) => tap(find.byKey(Key(key)));
    Future<void> tapText(String text) => tap(find.text(text));

    Future<void> enter(String key, String text) async {
      final finder = find.byKey(Key(key));
      await waitFor(finder);
      await tester.enterText(finder, text);
      await pumpFor(const Duration(milliseconds: 300));
    }

    Future<void> logout() async {
      await tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Tôi')));
      await tester.scrollUntilVisible(
        find.text('Đăng xuất'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tapText('Đăng xuất');
      await tapKey('logout.confirm');
      await waitFor(find.text('Chào mừng trở lại'));
    }

    Future<void> login(String email) async {
      await enter('login.email', email);
      await enter('login.password', password);
      await tapKey('login.submit');
      await waitFor(find.byType(NavigationBar));
    }

    Future<void> register(String name, String email) async {
      await tapKey('login.toRegister');
      await enter('register.name', name);
      await enter('register.email', email);
      await enter('register.password', password);
      await enter('register.confirm', password);
      await tapKey('register.submit');
      await tapKey('terms.check');
      await tapKey('terms.accept');
      await waitFor(find.text('Chưa có chuyến đi nào'));
    }

    Future<void> openTrip() async {
      await tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Chuyến đi')));
      await tapText('Đà Lạt cùng nhóm');
      await waitFor(find.text('Lịch trình'));
    }

    Future<void> addItem(String title, ClockTime at) async {
      await tapKey('item.add');
      await enter('item.title', title);
      tester.state<ItemFormSheetState>(find.byType(ItemFormSheet)).setTimes(at, null);
      await pumpFor(const Duration(milliseconds: 300));
      await tapKey('item.save');
      await waitFor(find.text(title));
    }

    app.main();
    await binding.convertFlutterSurfaceToImage();
    await waitFor(find.text('Chào mừng trở lại'), seconds: 30);
    await screenshot('login');

    // 1. A registers and creates a trip with one item.
    await register('An', emailA);
    await screenshot('a-empty-trips');
    await tapText('Tạo chuyến đi');
    await enter('trip.name', 'Đà Lạt cùng nhóm');
    await tapKey('trip.province');
    await enter('province.search', 'lam dong');
    await tapText('Lâm Đồng');
    tester
        .state<TripFormScreenState>(find.byType(TripFormScreen))
        .setDates(start, DateTime(start.year, start.month, start.day + 2));
    await screenshot('a-trip-form');
    await tapKey('trip.save');
    await waitFor(find.text('Lịch trình'));
    await addItem('Ăn sáng bánh căn', ClockTime.hm(8, 0));
    await screenshot('a-trip-with-item');
    await tapText('Đồ mang');
    // Let the tab finish sliding in before typing: a tap mid-animation lands on another tab.
    await pumpFor(const Duration(seconds: 1));
    await enter('packing.input', 'Áo ấm');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(find.text('Đã chuẩn bị 0/1'));
    await screenshot('a-packing');

    // 2. A invites a viewer by room code.
    await tapText('Nhóm');
    await tapKey('members.invite');
    await tapKey('invite.create');
    await waitFor(find.byKey(const Key('invite.share')));
    final code = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((t) => RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(t));
    await screenshot('a-invite-code');
    Navigator.of(tester.element(find.byKey(const Key('invite.share')))).pop();
    await pumpFor(const Duration(milliseconds: 600));
    await logout();

    // 3. B registers, joins with the code as a viewer: no edit controls.
    await register('Bình', emailB);
    await tapText('Nhập mã phòng');
    await enter('join.code', code.toLowerCase());
    await tapKey('join.go');
    await waitFor(find.byKey(const Key('join.confirm')));
    await screenshot('b-join-preview');
    await tapKey('join.confirm');
    await waitFor(find.text('Ăn sáng bánh căn'));
    expect(find.byKey(const Key('item.add')), findsNothing);
    expect(find.byKey(const Key('trip.edit')), findsNothing);
    await screenshot('b-viewer-read-only');
    await tapText('Đồ mang');
    await waitFor(find.text('Áo ấm'));
    expect(find.byKey(const Key('packing.input')), findsNothing);
    await logout();

    // 4. A promotes B to editor.
    await login(emailA);
    await openTrip();
    await tapText('Nhóm');
    await tap(find.byWidgetPredicate((w) => w is PopupMenuButton));
    await tapText('Đặt quyền Chỉnh sửa');
    await waitFor(find.text('Chỉnh sửa'));
    await screenshot('a-promoted-b');
    await logout();

    // 5. B, now an editor, adds an item; A sees it.
    await login(emailB);
    await openTrip();
    await addItem('Cà phê của Bình', ClockTime.hm(10, 0));
    await screenshot('b-editor-added-item');
    await tapText('Đồ mang');
    await pumpFor(const Duration(seconds: 1));
    await tester.tap(find.byType(Checkbox));
    await waitFor(find.text('Bình đã chuẩn bị'));
    await logout();
    await login(emailA);
    await openTrip();
    await waitFor(find.text('Cà phê của Bình'));
    await screenshot('a-sees-b-item');
    await tapText('Đồ mang');
    await waitFor(find.text('Bình đã chuẩn bị'));
    await screenshot('a-sees-b-packed');
    await tapText('Lịch trình');

    // 6. A shortens the trip: day 1 items would be lost, so the app asks first.
    await tapKey('trip.edit');
    // Wait for the trip to load: filling the form from the server would undo dates set earlier.
    await waitFor(find.byKey(const Key('trip.save')));
    tester
        .state<TripFormScreenState>(find.byType(TripFormScreen))
        .setDates(
          DateTime(start.year, start.month, start.day + 1),
          DateTime(start.year, start.month, start.day + 2),
        );
    await tapKey('trip.save');
    await waitFor(find.byKey(const Key('trip.confirmShrink')));
    await screenshot('a-shrink-confirmation');
    await tapKey('trip.confirmShrink');
    await waitFor(find.text('Lịch trình'));
    // The trip reloads from the server after the change; wait for the removed item to go.
    await waitGone(find.text('Ăn sáng bánh căn'));

    // 7. The map tab opens (tiles need a Maps key; markers and filters work without).
    await tapText('Bản đồ');
    await waitFor(find.byKey(const Key('map.day.all')));
    await screenshot('a-map-tab');
    await logout();

    // 8. Forgot password (code is read from the backend log after this run).
    await tapKey('login.forgot');
    await enter('forgot.email', emailA);
    await tapKey('forgot.send');
    await waitFor(find.byKey(const Key('forgot.code')));
    await screenshot('a-forgot-code-step');
    await tap(find.byType(BackButton));
    await waitFor(find.text('Chào mừng trở lại'));

    // 9. B deletes their account; A's trip is unaffected.
    await login(emailB);
    await tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Tôi')));
    await tester.scrollUntilVisible(
      find.text('Xoá tài khoản'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapText('Xoá tài khoản');
    await enter('delete.password', password);
    await tapKey('delete.submit');
    await tapKey('delete.confirm');
    await waitFor(find.text('Chào mừng trở lại'));
    await screenshot('b-deleted');
    await login(emailA);
    await openTrip();
    await tapText('Nhóm');
    await waitFor(find.text('An (bạn)'));
    expect(find.text('Bình'), findsNothing);
    await screenshot('a-trip-after-b-deleted');

    // Leave the emails for the forgot-password check that follows.
    debugPrint('E2E_EMAIL_A=$emailA');
  });
}
