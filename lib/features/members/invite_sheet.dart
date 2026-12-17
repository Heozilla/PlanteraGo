import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/share.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/qr_code_view.dart';
import '../trips/models.dart';
import 'members_repository.dart';

/// Creates an invite and shows its room code and link, ready to share.
Future<void> showInviteSheet(
  BuildContext context, {
  required String tripId,
  required String tripName,
  required TripRole myRole,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _InviteSheet(tripId: tripId, tripName: tripName, myRole: myRole),
);

String inviteShareText(String tripName, Invite invite) =>
    'Tham gia chuyến đi "$tripName" trên PlanteraGo: ${invite.linkUrl} (mã phòng ${invite.roomCode})';

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.tripId, required this.tripName, required this.myRole});

  final String tripId;
  final String tripName;
  final TripRole myRole;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  TripRole _role = TripRole.viewer;
  Invite? _invite;
  bool _busy = false;
  String? _error;

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final invite = await ref.read(membersRepositoryProvider).createInvite(widget.tripId, _role);
      ref.invalidate(invitesProvider(widget.tripId));
      setState(() => _invite = invite);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invite = _invite;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Mời bạn bè', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          FormErrorBanner(_error),
          if (invite == null) ...[
            if (widget.myRole.isOwner)
              SegmentedButton<TripRole>(
                segments: const [
                  ButtonSegment(
                    value: TripRole.editor,
                    label: Text('Chỉnh sửa', key: Key('invite.role.editor')),
                    icon: Icon(Icons.edit_outlined),
                  ),
                  ButtonSegment(
                    value: TripRole.viewer,
                    label: Text('Chỉ xem', key: Key('invite.role.viewer')),
                    icon: Icon(Icons.visibility_outlined),
                  ),
                ],
                selected: {_role},
                onSelectionChanged: _busy ? null : (s) => setState(() => _role = s.first),
              )
            else
              const Text('Người được mời sẽ có quyền Chỉ xem'),
            const SizedBox(height: 8),
            Text(
              _role == TripRole.editor
                  ? 'Người tham gia được sửa lịch trình và mời thêm người xem.'
                  : 'Người tham gia chỉ xem được lịch trình.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              key: const Key('invite.create'),
              label: 'Tạo lời mời',
              busy: _busy,
              onPressed: _create,
            ),
          ] else ...[
            Center(
              child: QrCodeView(
                key: const Key('invite.qr'),
                data: invite.linkUrl ?? invite.roomCode,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Quét mã QR để tham gia chuyến đi',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Text('Mã phòng', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.blue.withValues(alpha: 0.25)),
              ),
              child: Text(
                invite.roomCode,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  letterSpacing: 6,
                  fontWeight: FontWeight.w800,
                  color: AppColors.blue,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (invite.linkUrl != null)
              SelectableText(invite.linkUrl!, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
              'Quyền ${invite.role.label} · hết hạn ${formatDate(invite.expiresAt)}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              key: const Key('invite.share'),
              label: 'Chia sẻ lời mời',
              icon: const Icon(Icons.share),
              onPressed: () => ref
                  .read(sharerProvider)
                  .shareText(inviteShareText(widget.tripName, invite), subject: widget.tripName),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: invite.roomCode));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Đã sao chép mã phòng')));
              },
              icon: const Icon(Icons.copy),
              label: const Text('Sao chép mã phòng'),
            ),
          ],
        ],
      ),
    );
  }
}
