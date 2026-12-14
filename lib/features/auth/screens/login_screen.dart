import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/validators.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../auth_controller.dart';
import 'auth_scaffold.dart';

/// Email/password sign-in plus Google. After success the router sends the user to `from`
/// (the page that asked for sign-in) or to the trips tab.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.from});

  final String? from;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    await _run(() => ref.read(authControllerProvider.notifier).login(_email.text, _password.text));
  }

  Future<void> _google() async {
    if (_busy) return;
    await _run(() => ref.read(authControllerProvider.notifier).loginWithGoogle());
  }

  Map<String, String> get _fromQuery => widget.from == null ? {} : {'from': widget.from!};

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Chào mừng trở lại',
      subtitle: 'Đăng nhập để cùng nhóm lên lịch trình',
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormErrorBanner(_error),
              AppTextField(
                key: const Key('login.email'),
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
                key: const Key('login.password'),
                controller: _password,
                label: 'Mật khẩu',
                icon: Icons.lock_outline,
                password: true,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                validator: validatePassword,
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('login.forgot'),
                  onPressed: _busy ? null : () => context.push('/forgot'),
                  child: const Text('Quên mật khẩu?'),
                ),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                key: const Key('login.submit'),
                label: 'Đăng nhập',
                busy: _busy,
                onPressed: _submit,
              ),
              const OrDivider(),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  key: const Key('login.google'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _busy ? null : _google,
                  icon: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.surfaceSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Text(
                      'G',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        color: AppColors.blue,
                      ),
                    ),
                  ),
                  label: const Text('Tiếp tục với Google'),
                ),
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Chưa có tài khoản?'),
                  TextButton(
                    key: const Key('login.toRegister'),
                    onPressed: _busy
                        ? null
                        : () => context.go(
                            Uri(
                              path: '/register',
                              queryParameters: _fromQuery.isEmpty ? null : _fromQuery,
                            ).toString(),
                          ),
                    child: const Text('Đăng ký'),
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
