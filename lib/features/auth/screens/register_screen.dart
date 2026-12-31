import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_error.dart';
import '../../../core/links.dart';
import '../../../core/validators.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../auth_controller.dart';
import 'auth_scaffold.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.from});

  final String? from;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .register(_email.text, _password.text, _name.text);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fromQuery = widget.from == null ? <String, String>{} : {'from': widget.from!};
    return AuthScaffold(
      title: 'Tạo tài khoản',
      subtitle: 'Lên lịch cùng nhau · Đi muôn nơi',
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormErrorBanner(_error),
              AppTextField(
                key: const Key('register.name'),
                controller: _name,
                label: 'Tên hiển thị',
                icon: Icons.person_outline,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                maxLength: 60,
                validator: validateDisplayName,
                enabled: !_busy,
                helperText: 'Bạn bè trong chuyến đi sẽ thấy tên này',
              ),
              const SizedBox(height: 16),
              AppTextField(
                key: const Key('register.email'),
                controller: _email,
                label: 'Email',
                icon: Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                validator: validateEmail,
                enabled: !_busy,
              ),
              const SizedBox(height: 16),
              AppTextField(
                key: const Key('register.password'),
                controller: _password,
                label: 'Mật khẩu',
                icon: Icons.lock_outline,
                password: true,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                validator: validatePassword,
                enabled: !_busy,
                helperText: 'Tối thiểu $minPasswordLength ký tự',
              ),
              const SizedBox(height: 16),
              AppTextField(
                key: const Key('register.confirm'),
                controller: _confirm,
                label: 'Nhập lại mật khẩu',
                icon: Icons.lock_outline,
                password: true,
                textInputAction: TextInputAction.done,
                validator: validateConfirmation(() => _password.text),
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
              ),
              TextButton(
                onPressed: () => openPublicPage(context, ref, '/terms'),
                child: const Text('Đọc Điều khoản sử dụng'),
              ),
              PrimaryButton(
                key: const Key('register.submit'),
                label: 'Đăng ký',
                busy: _busy,
                onPressed: _submit,
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Đã có tài khoản?'),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => context.go(
                            Uri(
                              path: '/login',
                              queryParameters: fromQuery.isEmpty ? null : fromQuery,
                            ).toString(),
                          ),
                    child: const Text('Đăng nhập'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
