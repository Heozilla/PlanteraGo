import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/core/share.dart';
import 'package:planterago/core/widgets/qr_code_view.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/members/members_repository.dart';
import 'package:planterago/features/trips/models.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../core/fake_adapter.dart';
import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

final myId = meJson()['id'] as String;

Map<String, dynamic> memberJson(String id, String name, String role) => {
  'user_id': id,
  'display_name': name,
  'avatar_url': null,
  'role': role,
  'joined_at': '2026-12-01T00:00:00Z',
};

Map<String, dynamic> previewJson({bool alreadyMember = false}) => {
  'trip_id': 't9',
  'trip_name': 'Phú Quốc hè',
  'owner_name': 'Chi',
  'start_date': '2027-06-01',
  'end_date': '2027-06-04',
  'member_count': 3,
  'role': 'viewer',
  'already_member': alreadyMember,
};

class FakeMembersRepository implements MembersRepository {
  FakeMembersRepository({List<Map<String, dynamic>>? members})
    : rows = members ?? [memberJson(myId, 'An', 'owner'), memberJson('u2', 'Bình', 'editor')];

  List<Map<String, dynamic>> rows;
  final calls = <String>[];
  Map<String, dynamic> previewResult = previewJson();

  @override
  Future<List<Member>> members(String tripId) async => [for (final r in rows) Member.fromJson(r)];

  @override
  Future<List<Invite>> invites(String tripId) async => [];

  @override
  Future<Invite> createInvite(String tripId, TripRole role) async {
    calls.add('invite ${role.name}');
    return Invite.fromJson({
      'id': 'i1',
      'role': role.name,
      'room_code': 'ABC234',
      'link_url': 'https://planterago.test/j/tok-xyz',
      'expires_at': '2027-01-09T00:00:00Z',
      'use_count': 0,
    });
  }

  @override
  Future<void> revokeInvite(String tripId, String inviteId) async => calls.add('revoke $inviteId');

  @override
  Future<Member> changeRole(String tripId, String userId, TripRole role) async {
    calls.add('role $userId ${role.name}');
    final row = {...rows.firstWhere((r) => r['user_id'] == userId), 'role': role.name};
    return Member.fromJson(row);
  }

  @override
  Future<void> removeMember(String tripId, String userId) async => calls.add('remove $userId');

  @override
  Future<void> leave(String tripId) async => calls.add('leave');

  @override
  Future<InvitePreview> preview(InviteRef invite) async {
    calls.add('preview ${invite.code ?? invite.token}');
    return InvitePreview.fromJson(previewResult);
  }

  @override
  Future<String> join(InviteRef invite) async {
    calls.add('join ${invite.code ?? invite.token}');
    return 't9';
  }
}

class FakeSharer implements Sharer {
  final shared = <String>[];

  @override
  Future<void> shareText(String text, {String? subject}) async => shared.add(text);

  @override
  Future<void> shareFile(Uint8List bytes, {required String name, required String mimeType}) async =>
      shared.add(name);
}

class Setup {
  Setup(WidgetTester tester, {String role = 'owner', FakeMembersRepository? members})
    : members = members ?? FakeMembersRepository() {
    harness = AppHarness(
      tester,
      today: DateTime(2026, 12, 20),
      overrides: [
        itineraryRepositoryProvider.overrideWithValue(
          FakeItineraryRepository(
            trip: tripJson(id: 't1', name: 'Đà Lạt', role: role),
          ),
        ),
        tripCacheProvider.overrideWithValue(MemoryTripCache()),
        tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
        membersRepositoryProvider.overrideWithValue(this.members),
        sharerProvider.overrideWithValue(sharer),
      ],
    );
  }

  final FakeMembersRepository members;
  final sharer = FakeSharer();
  late final AppHarness harness;

  Future<void> openMembers() async {
    await harness.open('/trips/t1');
    await harness.tapText('Nhóm');
  }
}

void main() {
  testWidgets('owner_sees_role_menu_editor_sees_viewer_only_invite', (tester) async {
    final owner = Setup(tester);
    await owner.openMembers();

    expect(find.text('Bình'), findsOneWidget);
    expect(find.text('An (bạn)'), findsOneWidget);
    expect(find.byKey(Key('member.menu.$myId')), findsNothing);
    await owner.harness.tapKey('member.menu.u2');
    expect(find.text('Chuyển quyền chủ'), findsOneWidget);
    await owner.harness.tapText('Đặt quyền Chỉ xem');
    expect(owner.members.calls, ['role u2 viewer']);

    await owner.harness.tapKey('members.invite');
    expect(find.byKey(const Key('invite.role.editor')), findsOneWidget);
    expect(find.byKey(const Key('invite.role.viewer')), findsOneWidget);
  });

  testWidgets('editor_invites_viewers_only_and_has_no_role_menu', (tester) async {
    final editor = Setup(
      tester,
      role: 'editor',
      members: FakeMembersRepository(
        members: [memberJson('u1', 'Chi', 'owner'), memberJson(myId, 'An', 'editor')],
      ),
    );
    await editor.openMembers();

    await editor.harness.tapKey('member.menu.u1');
    expect(find.text('Đặt quyền Chỉnh sửa'), findsNothing);
    expect(find.text('Cấm tham gia lại'), findsNothing);
    expect(find.text('Chặn người dùng'), findsOneWidget);
    await editor.harness.tapText('Báo cáo thành viên');
    expect(find.byKey(const Key('report.send')), findsOneWidget);
    await editor.harness.tapKey('report.back');
    await tester.pumpAndSettle();
    await editor.harness.tapKey('members.invite');
    expect(find.byKey(const Key('invite.role.editor')), findsNothing);
    expect(find.text('Người được mời sẽ có quyền Chỉ xem'), findsOneWidget);
    await editor.harness.tapKey('invite.create');
    expect(editor.members.calls, ['invite viewer']);
  });

  testWidgets('invite_sheet_shows_code_and_share_text', (tester) async {
    final s = Setup(tester);
    await s.openMembers();

    await s.harness.tapKey('members.invite');
    await s.harness.tapKey('invite.role.editor');
    await s.harness.tapKey('invite.create');

    expect(s.members.calls, ['invite editor']);
    expect(find.byKey(const Key('invite.qr')), findsOneWidget);
    expect(
      tester.widget<QrCodeView>(find.byKey(const Key('invite.qr'))).data,
      'https://planterago.test/j/tok-xyz',
    );
    expect(find.text('Quét mã QR để tham gia chuyến đi'), findsOneWidget);
    expect(find.text('ABC234'), findsOneWidget);
    expect(find.text('https://planterago.test/j/tok-xyz'), findsOneWidget);
    await s.harness.tapKey('invite.share');
    expect(s.sharer.shared, [
      'Tham gia chuyến đi "Đà Lạt" trên PlanteraGo: https://planterago.test/j/tok-xyz '
          '(mã phòng ABC234)',
    ]);
  });

  testWidgets('member_can_leave_trip', (tester) async {
    final s = Setup(
      tester,
      role: 'viewer',
      members: FakeMembersRepository(
        members: [memberJson('u1', 'Chi', 'owner'), memberJson(myId, 'An', 'viewer')],
      ),
    );
    await s.openMembers();

    expect(find.byKey(const Key('members.invite')), findsNothing);
    final cache = s.harness.container.read(tripCacheProvider);
    expect(await cache.read('t1'), isNotNull);
    await s.harness.tapKey('members.leave');
    await s.harness.tapKey('members.confirmLeave');

    expect(s.members.calls, ['leave']);
    expect(await cache.read('t1'), isNull);
    expect(s.harness.location, '/trips');
  });

  testWidgets('join_preview_then_join_navigates_to_trip', (tester) async {
    final s = Setup(tester);
    await s.harness.open('/join?code=ABC234');

    expect(find.text('Phú Quốc hè'), findsOneWidget);
    expect(find.textContaining('Chi'), findsWidgets);
    expect(find.textContaining('Chỉ xem'), findsWidgets);
    await s.harness.tapKey('join.confirm');

    expect(s.members.calls, ['preview ABC234', 'join ABC234']);
    expect(s.harness.location, '/trips/t9');
  });

  testWidgets('pending_invite_survives_login', (tester) async {
    final s = Setup(tester);
    await s.harness.open('/j/tok-xyz', signedIn: false);
    expect(s.harness.location, startsWith('/login'));

    await s.harness.enter('login.email', 'an@example.com');
    await s.harness.enter('login.password', 'matkhau123');
    await s.harness.tapKey('login.submit');

    expect(s.harness.location, '/trips/join?token=tok-xyz');
    expect(find.text('Phú Quốc hè'), findsOneWidget);
    expect(s.members.calls, ['preview tok-xyz']);
  });

  testWidgets('already_member_opens_trip_directly', (tester) async {
    final s = Setup(tester);
    s.members.previewResult = previewJson(alreadyMember: true);
    await s.harness.open('/join?code=ABC234');

    expect(s.harness.location, '/trips/t9');
    expect(s.members.calls, ['preview ABC234']);
  });

  testWidgets('code_input_uppercases_and_strips_spaces', (tester) async {
    final s = Setup(tester);
    await s.harness.open('/join');

    await s.harness.enter('join.input', ' ab c-234 ');
    await s.harness.tapKey('join.lookup');

    expect(s.members.calls.first, 'preview ABC234');
    expect(find.text('Phú Quốc hè'), findsOneWidget);
  });

  testWidgets('invalid_invite_shows_server_message', (tester) async {
    final s = Setup(tester, members: _InvalidInvites());
    await s.harness.open('/join?code=ZZZ999');

    expect(
      find.text('Mã mời hoặc link mời không đúng, đã hết hạn hoặc đã bị thu hồi'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('join.input')), findsOneWidget);
  });
}

class _InvalidInvites extends FakeMembersRepository {
  @override
  Future<InvitePreview> preview(InviteRef invite) async => throw const ApiError(
    code: 'invite_invalid',
    message: 'Mã mời hoặc link mời không đúng, đã hết hạn hoặc đã bị thu hồi',
    status: 404,
  );
}
