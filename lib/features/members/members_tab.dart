import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_controller.dart';
import '../itinerary/trip_cache.dart';
import '../itinerary/trip_detail_controller.dart';
import '../safety/report_screen.dart';
import '../safety/restrictions.dart';
import '../trips/models.dart';
import '../trips/trip_card.dart';
import '../trips/trips_repository.dart';
import 'invite_sheet.dart';
import 'members_repository.dart';

enum _Action { makeEditor, makeViewer, transfer, remove, report, block, ban }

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
      case _Action.report:
        return ReportScreen(
          tripId: _tripId,
          title: 'Báo cáo thành viên',
          kind: 'member',
          targetId: member.userId,
        ).open(context);
      case _Action.block || _Action.ban:
        final ban = action == _Action.ban;
        final remove = !ban && member.blocked;
        if (!await _confirm(
              context,
              ban
                  ? 'Cấm tham gia chuyến đi?'
                  : remove
                  ? 'Bỏ chặn thành viên?'
                  : 'Chặn ${member.displayName}?',
              ban
                  ? 'Người này sẽ bị loại và không thể dùng mã, QR hoặc liên kết để tham gia lại cho đến khi bạn bỏ cấm.'
                  : remove
                  ? 'Bạn sẽ thấy lại nhật ký và ảnh đại diện của người này.'
                  : 'Ẩn nhật ký và ảnh đại diện của người này trong mọi chuyến đi. Bạn sẽ không mở được lời mời họ tạo hoặc chuyến họ làm chủ qua mã mời. Cả hai vẫn thấy lịch trình, đồ cần mang và khoản chi chung.',
              ban
                  ? 'Cấm tham gia'
                  : remove
                  ? 'Bỏ chặn'
                  : 'Chặn',
            ) ||
            !context.mounted) {
          return;
        }
        return _run(
          messenger,
          () => changeRestriction(ref, member.userId, tripId: _tripId, ban: ban, remove: remove),
        );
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
    if (confirmed != true || !context.mounted) return;
    await _run(messenger, () async {
      final cache = ref.read(tripCacheProvider);
      final session = cache.session;
      await ref.read(membersRepositoryProvider).leave(_tripId);
      if (cache.session != session) return;
      await cache.remove(_tripId);
      if (!context.mounted) return;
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
          if (role.canEdit && online) ...[
            Container(
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(20),
                boxShadow: AppColors.primaryGlow,
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mời bạn bè cùng lên lịch',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Chia sẻ mã phòng hoặc liên kết tham gia nhanh.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('members.invite'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => showInviteSheet(
                        context,
                        tripId: _tripId,
                        tripName: detail.trip.name,
                        myRole: role,
                      ),
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text(
                        'Mời bạn bè',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Thành viên (${list.length})',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.cardShadows,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 68),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      leading: UserAvatar(name: list[i].displayName, url: list[i].avatarUrl),
                      title: Text(
                        list[i].userId == myId
                            ? '${list[i].displayName} (bạn)'
                            : list[i].displayName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        'Tham gia ${formatDate(list[i].joinedAt.toLocal())}',
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RoleBadge(list[i].role),
                          if (online && list[i].userId != myId)
                            PopupMenuButton<_Action>(
                              key: Key('member.menu.${list[i].userId}'),
                              onSelected: (action) => _onAction(context, ref, list[i], action),
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: _Action.report,
                                  child: Text('Báo cáo thành viên'),
                                ),
                                PopupMenuItem(
                                  value: _Action.block,
                                  child: Text(list[i].blocked ? 'Bỏ chặn' : 'Chặn người dùng'),
                                ),
                                if (role.isOwner) ...[
                                  if (list[i].role != TripRole.editor)
                                    const PopupMenuItem(
                                      value: _Action.makeEditor,
                                      child: Text('Đặt quyền Chỉnh sửa'),
                                    ),
                                  if (list[i].role != TripRole.viewer)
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
                                  const PopupMenuItem(
                                    value: _Action.ban,
                                    child: Text('Cấm tham gia lại'),
                                  ),
                                ],
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (role.isOwner && online) ...[
            TextButton.icon(
              onPressed: () => showRestrictions(context, tripId: _tripId),
              icon: const Icon(Icons.person_off_outlined),
              label: const Text('Danh sách cấm tham gia'),
            ),
            _ActiveInvites(tripId: _tripId),
          ],
          const SizedBox(height: 18),
          if (online && !role.isOwner)
            OutlinedButton.icon(
              key: const Key('members.leave'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                side: const BorderSide(color: AppColors.dangerBorder),
                backgroundColor: AppColors.dangerBg,
              ),
              onPressed: () => _leave(context, ref),
              icon: const Icon(Icons.logout),
              label: const Text('Rời chuyến đi'),
            ),
          if (role.isOwner)
            Text(
              'Muốn rời chuyến đi? Hãy chuyển quyền chủ cho một thành viên khác trước.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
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
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Lời mời đang hiệu lực',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
            boxShadow: AppColors.cardShadows,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: Column(
              children: [
                for (var i = 0; i < invites.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        invites[i].roomCode,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          color: AppColors.blue,
                        ),
                      ),
                    ),
                    title: Text(
                      invites[i].role.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Hết hạn ${formatDate(invites[i].expiresAt)} · ${invites[i].useCount} lượt dùng',
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                    trailing: IconButton(
                      key: Key('invite.revoke.${invites[i].id}'),
                      tooltip: 'Thu hồi',
                      icon: Icon(Icons.block, color: Theme.of(context).colorScheme.error),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await ref
                              .read(membersRepositoryProvider)
                              .revokeInvite(tripId, invites[i].id);
                          ref.invalidate(invitesProvider(tripId));
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Đã thu hồi lời mời')),
                          );
                        } on ApiError catch (e) {
                          messenger.showSnackBar(SnackBar(content: Text(e.message)));
                        }
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
