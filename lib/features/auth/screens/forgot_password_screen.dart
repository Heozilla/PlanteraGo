import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_error.dart';
import '../../../core/validators.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../data/auth_repository.dart';
import 'auth_scaffold.dart';

/// Two steps: ask for a 6-digit code by email, then enter it with a new password.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      return true;
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (_busy || !_emailForm.currentState!.validate()) return;
    final sent = await _run(
      () => ref.read(authRepositoryProvider).forgotPassword(_email.text.trim()),
    );
    if (sent && mounted) setState(() => _codeSent = true);
  }

  Future<void> _reset() async {
    if (_busy || !_resetForm.currentState!.validate()) return;
    final done = await _run(
      () => ref
          .read(authRepositoryProvider)
          .resetPassword(_email.text.trim(), _code.text.trim(), _password.text),
    );
    if (!done || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Đã đổi mật khẩu, hãy đăng nhập')));
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Quên mật khẩu',
      subtitle: _codeSent
          ? 'Nhập mã 6 số trong email và mật khẩu mới'
          : 'Nhập email đăng ký, chúng tôi sẽ gửi mã khôi phục',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [FormErrorBanner(_error), if (!_codeSent) _emailStep() else _resetStep()],
      ),
    );
  }

  Widget _emailStep() {
    return Form(
      key: _emailForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            key: const Key('forgot.email'),
            controller: _email,
            label: 'Email',
            icon: Icons.mail_outline,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            validator: validateEmail,
            enabled: !_busy,
            onSubmitted: (_) => _sendCode(),
          ),
          const SizedBox(height: 24),
          PrimaryButton(
            key: const Key('forgot.send'),
            label: 'Gửi mã',
            busy: _busy,
            onPressed: _sendCode,
          ),
        ],
      ),
    );
  }

  Widget _resetStep() {
    return Form(
      key: _resetForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Nếu ${_email.text.trim()} đã đăng ký, mã 6 số đã được gửi tới email này. '
            'Mã có hiệu lực trong 15 phút.',
          ),
          const SizedBox(height: 16),
          AppTextField(
            key: const Key('forgot.code'),
            controller: _code,
            label: 'Mã 6 số',
            icon: Icons.pin_outlined,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            validator: validateResetCode,
            enabled: !_busy,
          ),
          const SizedBox(height: 16),
          AppTextField(
            key: const Key('forgot.password'),
            controller: _password,
            label: 'Mật khẩu mới',
            icon: Icons.lock_outline,
            password: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            validator: validatePassword,
            enabled: !_busy,
          ),
          const SizedBox(height: 16),
          AppTextField(
            key: const Key('forgot.confirm'),
            controller: _confirm,
            label: 'Nhập lại mật khẩu mới',
            icon: Icons.lock_outline,
            password: true,
            textInputAction: TextInputAction.done,
            validator: validateConfirmation(() => _password.text),
            enabled: !_busy,
            onSubmitted: (_) => _reset(),
          ),
          const SizedBox(height: 24),
          PrimaryButton(
            key: const Key('forgot.reset'),
            label: 'Đổi mật khẩu',
            busy: _busy,
            onPressed: _reset,
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: _busy ? null : _sendCode, child: const Text('Gửi lại mã')),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _codeSent = false;
                    _error = null;
                  }),
            child: const Text('Đổi email'),
          ),
        ],
      ),
    );
  }
}
