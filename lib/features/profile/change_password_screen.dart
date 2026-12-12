import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/validators.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../auth/auth_controller.dart';
import 'profile_repository.dart';

/// "Đổi mật khẩu" (needs the current one) or, for Google-only accounts, "Đặt mật khẩu".
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_current, _new, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(bool hasPassword) async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(profileRepositoryProvider)
          .changePassword(
            currentPassword: hasPassword ? _current.text : null,
            newPassword: _new.text,
          );
      final me = ref.read(authControllerProvider).value;
      if (me != null) {
        await ref.read(authControllerProvider.notifier).setMe(me.copyWith(hasPassword: true));
      }
      messenger.showSnackBar(
        SnackBar(content: Text(hasPassword ? 'Đã đổi mật khẩu' : 'Đã đặt mật khẩu')),
      );
      router.go('/me');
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
    final hasPassword = me.hasPassword;
    return Scaffold(
      appBar: AppBar(title: Text(hasPassword ? 'Đổi mật khẩu' : 'Đặt mật khẩu')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!hasPassword)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Bạn đang đăng nhập bằng Google. Đặt mật khẩu để có thể đăng nhập bằng email.',
                  ),
                ),
              FormErrorBanner(_error),
              if (hasPassword) ...[
                AppTextField(
                  key: const Key('password.current'),
                  controller: _current,
                  label: 'Mật khẩu hiện tại',
                  icon: Icons.lock_outline,
                  password: true,
                  autofillHints: const [AutofillHints.password],
                  validator: (v) => (v ?? '').isEmpty ? 'Vui lòng nhập mật khẩu hiện tại' : null,
                  enabled: !_busy,
                ),
                const SizedBox(height: 16),
              ],
              AppTextField(
                key: const Key('password.new'),
                controller: _new,
                label: 'Mật khẩu mới',
                icon: Icons.lock_reset,
                password: true,
                autofillHints: const [AutofillHints.newPassword],
                validator: validatePassword,
                enabled: !_busy,
                helperText: 'Tối thiểu $minPasswordLength ký tự',
              ),
              const SizedBox(height: 16),
              AppTextField(
                key: const Key('password.confirm'),
                controller: _confirm,
                label: 'Nhập lại mật khẩu mới',
                icon: Icons.lock_reset,
                password: true,
                validator: validateConfirmation(() => _new.text),
                enabled: !_busy,
                onSubmitted: (_) => _submit(hasPassword),
              ),
              const SizedBox(height: 12),
              if (hasPassword)
                const Text('Các thiết bị khác sẽ bị đăng xuất; thiết bị này vẫn giữ đăng nhập.'),
              const SizedBox(height: 24),
              PrimaryButton(
                key: const Key('password.submit'),
                label: hasPassword ? 'Đổi mật khẩu' : 'Đặt mật khẩu',
                busy: _busy,
                onPressed: () => _submit(hasPassword),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
