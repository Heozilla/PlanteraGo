import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../safety/report_screen.dart';
import '../trips/trips_repository.dart';
import 'members_repository.dart';

/// Preview of the invite identified by a room code or a link token.
final invitePreviewProvider = FutureProvider.autoDispose.family<InvitePreview, (String?, String?)>((
  ref,
  key,
) {
  final (code, token) = key;
  return ref
      .watch(membersRepositoryProvider)
      .preview(code != null ? InviteRef.code(code) : InviteRef.token(token!));
});

/// `/join?code=` or `/join?token=` (links `/j/<token>` land here): shows the trip, then joins.
/// Without either, asks for a room code.
class JoinScreen extends ConsumerStatefulWidget {
  const JoinScreen({super.key, this.code, this.token});

  final String? code;
  final String? token;

  @override
  ConsumerState<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends ConsumerState<JoinScreen> {
  final _input = TextEditingController();
  bool _busy = false;
  bool _opening = false;
  String? _error;

  String? get _code => widget.code == null ? null : normalizeRoomCode(widget.code!);

  bool get _hasInvite => (_code?.isNotEmpty ?? false) || (widget.token?.isNotEmpty ?? false);

  (String?, String?) get _key =>
      (_code?.isNotEmpty ?? false) ? (_code, null) : (null, widget.token);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _lookup() {
    final code = normalizeRoomCode(_input.text);
    if (code.isEmpty) return;
    context.go(Uri(path: '/trips/join', queryParameters: {'code': code}).toString());
  }

  Future<void> _join() async {
    final (code, token) = _key;
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tripId = await ref
          .read(membersRepositoryProvider)
          .join(code != null ? InviteRef.code(code) : InviteRef.token(token!));
      ref.invalidate(tripsProvider);
      router.go('/trips/$tripId');
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hasInvite) {
      final preview = ref.watch(invitePreviewProvider(_key)).value;
      if (preview != null && preview.alreadyMember && !_opening) {
        // Already in this trip: open it (after this frame, not while building).
        _opening = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go('/trips/${preview.tripId}');
        });
      }
    }
    final preview = _hasInvite ? ref.watch(invitePreviewProvider(_key)) : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tham gia chuyến đi'),
        leading: BackButton(onPressed: () => context.go('/trips')),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: switch (preview) {
          AsyncData(value: final p) when !p.alreadyMember => _previewCard(p),
          AsyncData() || AsyncLoading() when _hasInvite => const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(child: CircularProgressIndicator()),
          ),
          AsyncError(:final error) => _codeForm(
            error is ApiError ? error.message : 'Không mở được lời mời',
          ),
          _ => _codeForm(null),
        },
      ),
    );
  }

  Widget _codeForm(String? error) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormErrorBanner(error),
        const Text('Nhập mã phòng 6 ký tự mà bạn bè gửi cho bạn.'),
        const SizedBox(height: 16),
        AppTextField(
          key: const Key('join.input'),
          controller: _input,
          label: 'Mã phòng',
          icon: Icons.vpn_key_outlined,
          onSubmitted: (_) => _lookup(),
        ),
        const SizedBox(height: 16),
        PrimaryButton(key: const Key('join.lookup'), label: 'Tìm chuyến đi', onPressed: _lookup),
      ],
    );
  }

  Widget _previewCard(InvitePreview p) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormErrorBanner(_error),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.tripName, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('Chủ chuyến đi: ${p.ownerName}'),
                Text(formatDateRange(p.startDate, p.endDate)),
                Text('${p.memberCount} thành viên'),
                const SizedBox(height: 12),
                Text('Bạn sẽ tham gia với quyền ${p.role.label}.'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          key: const Key('join.confirm'),
          label: 'Tham gia',
          busy: _busy,
          onPressed: _join,
        ),
        TextButton.icon(
          icon: const Icon(Icons.flag_outlined),
          label: const Text('Báo cáo lời mời'),
          onPressed: _busy
              ? null
              : () => ReportScreen(
                  tripId: p.tripId,
                  title: 'Báo cáo lời mời',
                  invite: _key.$1 != null ? InviteRef.code(_key.$1!) : InviteRef.token(_key.$2!),
                ).open(context),
        ),
      ],
    );
  }
}
