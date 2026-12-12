import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_controller.dart';
import '../itinerary/trip_detail_controller.dart';
import '../trips/models.dart';
import '../trips/trip_card.dart';
import '../trips/trips_repository.dart';
import 'invite_sheet.dart';
import 'members_repository.dart';

enum _Action { makeEditor, makeViewer, transfer, remove }

/// "Thành viên" tab: who is in the trip, roles, invites, leaving.
class MembersTab extends ConsumerWidget {
  const MembersTab({super.key, required this.detail});

  final TripDetail detail;

  String get _tripId => detail.trip.id;

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
            FilledButton(
              key: const Key('members.confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _run(ScaffoldMessengerState messenger, Future<void> Function() action) async {
    try {
      await action();
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _onAction(BuildContext context, WidgetRef ref, Member member, _Action action) async {
    final repo = ref.read(membersRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case _Action.makeEditor || _Action.makeViewer:
        final role = action == _Action.makeEditor ? TripRole.editor : TripRole.viewer;
        await _run(messenger, () => repo.changeRole(_tripId, member.userId, role));
      case _Action.transfer:
        if (!context.mounted ||
            !await _confirm(
              context,
              'Chuyển quyền chủ?',
              '${member.displayName} sẽ thành chủ chuyến đi; bạn sẽ có quyền Chỉnh sửa.',
              'Chuyển quyền',
            )) {
          return;
        }
        await _run(messenger, () async {
          await repo.changeRole(_tripId, member.userId, TripRole.owner);
          ref.invalidate(tripDetailProvider(_tripId));
        });
      case _Action.remove:
        if (!context.mounted ||
            !await _confirm(
              context,
              'Xoá ${member.displayName} khỏi chuyến đi?',
              'Người này sẽ không xem được chuyến đi nữa.',
              'Xoá',
            )) {
          return;
        }
        await _run(messenger, () => repo.removeMember(_tripId, member.userId));
    }
    ref.invalidate(membersProvider);
  }

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rời chuyến đi?'),
        content: const Text('Bạn sẽ không xem được chuyến đi này nữa, trừ khi được mời lại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('members.confirmLeave'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rời'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(messenger, () async {
      await ref.read(membersRepositoryProvider).leave(_tripId);
      ref.invalidate(tripsProvider);
      router.go('/trips');
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(membersProvider((_tripId, detail.membersRevision)));
    final myId = ref.watch(authControllerProvider).value?.id;
    final role = detail.trip.myRole;
    final online = !detail.offline;
    return switch (members) {
      AsyncData(value: final list) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (role.canEdit && online)
            FilledButton.icon(
              key: const Key('members.invite'),
              onPressed: () => showInviteSheet(
                context,
                tripId: _tripId,
                tripName: detail.trip.name,
                myRole: role,
              ),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Mời bạn bè'),
            ),
          const SizedBox(height: 8),
          for (final member in list)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: UserAvatar(name: member.displayName, url: member.avatarUrl),
              title: Text(
                member.userId == myId ? '${member.displayName} (bạn)' : member.displayName,
              ),
              subtitle: Text('Tham gia ${formatDate(member.joinedAt.toLocal())}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RoleBadge(member.role),
                  if (role.isOwner && online && member.userId != myId)
                    PopupMenuButton<_Action>(
                      key: Key('member.menu.${member.userId}'),
                      onSelected: (action) => _onAction(context, ref, member, action),
                      itemBuilder: (context) => [
                        if (member.role != TripRole.editor)
                          const PopupMenuItem(
                            value: _Action.makeEditor,
                            child: Text('Đặt quyền Chỉnh sửa'),
                          ),
                        if (member.role != TripRole.viewer)
                          const PopupMenuItem(
                            value: _Action.makeViewer,
                            child: Text('Đặt quyền Chỉ xem'),
                          ),
                        const PopupMenuItem(
                          value: _Action.transfer,
                          child: Text('Chuyển quyền chủ'),
                        ),
                        const PopupMenuItem(
                          value: _Action.remove,
                          child: Text('Xoá khỏi chuyến đi'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          if (role.isOwner && online) _ActiveInvites(tripId: _tripId),
          const SizedBox(height: 16),
          if (online && !role.isOwner)
            OutlinedButton.icon(
              key: const Key('members.leave'),
              onPressed: () => _leave(context, ref),
              icon: const Icon(Icons.logout),
              label: const Text('Rời chuyến đi'),
            ),
          if (role.isOwner)
            Text(
              'Muốn rời chuyến đi? Hãy chuyển quyền chủ cho một thành viên khác trước.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
        ],
      ),
      AsyncError(:final error) => Center(
        child: Text(error is ApiError ? error.message : 'Không tải được danh sách thành viên'),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// The owner's list of invites still valid, with revoke buttons.
class _ActiveInvites extends ConsumerWidget {
  const _ActiveInvites({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invites = ref.watch(invitesProvider(tripId)).value ?? const <Invite>[];
    if (invites.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text('Lời mời đang hiệu lực', style: Theme.of(context).textTheme.titleSmall),
        for (final invite in invites)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.vpn_key_outlined),
            title: Text(invite.roomCode),
            subtitle: Text(
              '${invite.role.label} · hết hạn ${formatDate(invite.expiresAt)} · '
              '${invite.useCount} lượt dùng',
            ),
            trailing: IconButton(
              key: Key('invite.revoke.${invite.id}'),
              tooltip: 'Thu hồi',
              icon: const Icon(Icons.block),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref.read(membersRepositoryProvider).revokeInvite(tripId, invite.id);
                  ref.invalidate(invitesProvider(tripId));
                  messenger.showSnackBar(const SnackBar(content: Text('Đã thu hồi lời mời')));
                } on ApiError catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
            ),
          ),
      ],
    );
  }
}
