import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/links.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../auth/auth_controller.dart';
import '../auth/data/google_auth.dart';
import 'profile_repository.dart';

/// Permanent account deletion (required by Google Play). The user re-authenticates with the
/// password, or with Google for Google-only accounts, then confirms in a dialog.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  String? _idToken;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  bool get _ready => _password.text.isNotEmpty || _idToken != null;

  Future<void> _googleReauth() async {
    setState(() => _error = null);
    try {
      final token = await ref.read(googleAuthProvider).idToken();
      if (token != null && mounted) setState(() => _idToken = token);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá tài khoản vĩnh viễn?'),
        content: const Text(
          'Bạn sẽ mất hồ sơ và nhật ký. Chuyến đi bạn làm chủ sẽ được chuyển cho thành viên khác '
          'hoặc bị xoá nếu chỉ có mình bạn. Không thể hoàn tác.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('delete.confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá vĩnh viễn'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(profileRepositoryProvider)
          .deleteAccount(
            password: _password.text.isNotEmpty ? _password.text : null,
            idToken: _password.text.isEmpty ? _idToken : null,
          );
      await ref.read(authControllerProvider.notifier).signOutLocally();
      router.go('/login');
      messenger.showSnackBar(const SnackBar(content: Text('Tài khoản của bạn đã được xoá')));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).value;
    if (me == null) return const Scaffold(body: SizedBox.shrink());
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Xoá tài khoản')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Khi xoá tài khoản', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const _Bullet(
              'Hồ sơ, email, danh sách tỉnh đã đến và bài nhật ký sẽ bị xoá. '
              'Mọi phiên đăng nhập sẽ kết thúc.',
            ),
            const _Bullet(
              'Chuyến đi bạn làm chủ được chuyển cho thành viên khác. '
              'Chuyến chỉ có mình bạn sẽ bị xoá.',
            ),
            const _Bullet(
              'Nhóm giữ lại lịch trình, quỹ, khoản chi, đồ cần mang và ảnh bìa còn dùng.',
            ),
            const _Bullet(
              'Ảnh đại diện và ảnh nhật ký được xoá sau khi xoá tài khoản. '
              'Nếu có lỗi, tệp sẽ chờ xoá lại. Báo cáo vi phạm có thể được giữ lại.',
            ),
            TextButton(
              onPressed: _busy ? null : () => openPublicPage(context, ref, '/delete-data'),
              child: const Text('Xoá dữ liệu nhưng giữ tài khoản'),
            ),
            TextButton(
              onPressed: _busy ? null : () => openPublicPage(context, ref, '/privacy#luu-giu'),
              child: const Text('Xem thời gian lưu giữ dữ liệu'),
            ),
            const SizedBox(height: 20),
            FormErrorBanner(_error),
            if (me.hasPassword)
              AppTextField(
                key: const Key('delete.password'),
                controller: _password,
                label: 'Nhập mật khẩu để xác nhận',
                icon: Icons.lock_outline,
                password: true,
                enabled: !_busy,
              ),
            if (me.hasGoogle) ...[
              if (me.hasPassword) const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  key: const Key('delete.google'),
                  onPressed: _busy || _idToken != null ? null : _googleReauth,
                  icon: Icon(_idToken != null ? Icons.check_circle : Icons.verified_user_outlined),
                  label: Text(
                    _idToken != null ? 'Đã xác nhận bằng Google' : 'Xác nhận bằng Google',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('delete.submit'),
                style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
                onPressed: _busy || !_ready ? null : _delete,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Text('Xoá tài khoản'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  '),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
