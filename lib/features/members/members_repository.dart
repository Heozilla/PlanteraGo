import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/format.dart';
import '../trips/models.dart';

class Invite {
  const Invite({
    required this.id,
    required this.role,
    required this.roomCode,
    required this.linkUrl,
    required this.expiresAt,
    required this.useCount,
  });

  final String id;
  final TripRole role;
  final String roomCode;

  /// Only present right after creating the invite (the server keeps no copy of the token).
  final String? linkUrl;
  final DateTime expiresAt;
  final int useCount;

  factory Invite.fromJson(Map<String, dynamic> json) => Invite(
    id: json['id'] as String,
    role: TripRole.parse(json['role'] as String),
    roomCode: json['room_code'] as String,
    linkUrl: json['link_url'] as String?,
    expiresAt: DateTime.parse(json['expires_at'] as String).toLocal(),
    useCount: json['use_count'] as int,
  );
}

class InvitePreview {
  const InvitePreview({
    required this.tripId,
    required this.tripName,
    required this.ownerName,
    required this.startDate,
    required this.endDate,
    required this.memberCount,
    required this.role,
    required this.alreadyMember,
  });

  final String tripId;
  final String tripName;
  final String ownerName;
  final DateTime startDate;
  final DateTime endDate;
  final int memberCount;
  final TripRole role;
  final bool alreadyMember;

  factory InvitePreview.fromJson(Map<String, dynamic> json) => InvitePreview(
    tripId: json['trip_id'] as String,
    tripName: json['trip_name'] as String,
    ownerName: json['owner_name'] as String,
    startDate: parseApiDate(json['start_date'] as String),
    endDate: parseApiDate(json['end_date'] as String),
    memberCount: json['member_count'] as int,
    role: TripRole.parse(json['role'] as String),
    alreadyMember: json['already_member'] as bool,
  );
}

/// What identifies an invite: a room code or a link token.
class InviteRef {
  const InviteRef.code(String this.code) : token = null;
  const InviteRef.token(String this.token) : code = null;

  final String? code;
  final String? token;

  Map<String, String> get query => code != null ? {'code': code!} : {'token': token!};
}

/// Room codes as typed: upper case, no spaces or dashes.
String normalizeRoomCode(String input) => input.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

/// Members, invites and joining. Every method throws [ApiError].
class MembersRepository {
  MembersRepository(this._dio);

  final Dio _dio;

  Future<List<Member>> members(String tripId) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips/$tripId/members');
    return [for (final row in response.data!) Member.fromJson(row as Map<String, dynamic>)];
  });

  Future<List<Invite>> invites(String tripId) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips/$tripId/invites');
    return [for (final row in response.data!) Invite.fromJson(row as Map<String, dynamic>)];
  });

  Future<Invite> createInvite(String tripId, TripRole role) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips/$tripId/invites',
      data: {'role': role.name},
    );
    return Invite.fromJson(response.data!);
  });

  Future<void> revokeInvite(String tripId, String inviteId) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/invites/$inviteId'));

  /// [role] `owner` transfers ownership (the caller becomes an editor).
  Future<Member> changeRole(String tripId, String userId, TripRole role) => apiCall(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/trips/$tripId/members/$userId',
      data: {'role': role.name},
    );
    return Member.fromJson(response.data!);
  });

  Future<void> removeMember(String tripId, String userId) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/members/$userId'));

  Future<void> leave(String tripId) => apiCall(() => _dio.post<void>('/trips/$tripId/leave'));

  Future<InvitePreview> preview(InviteRef invite) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/invites/preview',
      queryParameters: invite.query,
    );
    return InvitePreview.fromJson(response.data!);
  });

  /// Returns the trip id.
  Future<String> join(InviteRef invite) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>('/invites/join', data: invite.query);
    return response.data!['trip_id'] as String;
  });
}

final membersRepositoryProvider = Provider<MembersRepository>(
  (ref) => MembersRepository(ref.watch(apiClientProvider)),
);

/// Members of a trip; the second key is the trip detail's members revision, so a change seen
/// by the 15 s poll reloads the list.
final membersProvider = FutureProvider.autoDispose.family<List<Member>, (String, int)>(
  (ref, key) => ref.watch(membersRepositoryProvider).members(key.$1),
);

final invitesProvider = FutureProvider.autoDispose.family<List<Invite>, String>(
  (ref, tripId) => ref.watch(membersRepositoryProvider).invites(tripId),
);
