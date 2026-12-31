import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_error.dart';
import '../../../core/links.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/primary_button.dart';
import '../../safety/report_screen.dart';
import '../auth_controller.dart';

class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key});

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  int? _checkedVersion;
  bool _busy = false;
  String? _error;

  Future<void> _submit(int? version) async {
    if (_busy || (version != null && _checkedVersion != version)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authControllerProvider.notifier);
      if (version == null) {
        await auth.refreshMe();
      } else {
        await auth.acceptTerms(version);
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          if (e.code == 'terms_version_changed') _checkedVersion = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(authControllerProvider).value?.termsVersion;
    final checked = version != null && _checkedVersion == version;
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: AppColors.surfaceSoft,
                      child: Icon(Icons.description_outlined, color: AppColors.blue, size: 30),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Điều khoản sử dụng',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Trước khi tham gia hoặc chia sẻ chuyến đi, hãy đọc quy tắc của PlanteraGo. '
                    'Chỉ đăng nội dung bạn có quyền chia sẻ. Không quấy rối, lừa đảo hoặc '
                    'tiết lộ thông tin riêng của người khác.',
                    style: TextStyle(height: 1.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  for (final (path, label) in const [
                    ('/terms', 'Đọc toàn bộ điều khoản'),
                    ('/privacy', 'Chính sách quyền riêng tư'),
                    ('/terms#bao-cao', 'Cách báo cáo vi phạm'),
                  ])
                    ListTile(
                      key: path == '/terms' ? const Key('terms.read') : null,
                      contentPadding: EdgeInsets.zero,
                      title: Text(label, style: const TextStyle(color: AppColors.deep)),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => openPublicPage(context, ref, path),
                    ),
                  TextButton.icon(
                    onPressed: () => reportFromTerms(context),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Báo cáo chuyến đi'),
                  ),
                  const Divider(),
                  if (version == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Chưa tải được phiên bản điều khoản. Hãy kết nối mạng và thử lại.',
                      ),
                    )
                  else
                    CheckboxListTile(
                      key: const Key('terms.check'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Tôi đã đọc và đồng ý với Điều khoản sử dụng phiên bản $version.',
                      ),
                      value: checked,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _checkedVersion = value == true ? version : null),
                    ),
                  const SizedBox(height: 16),
                  FormErrorBanner(_error),
                  PrimaryButton(
                    key: const Key('terms.accept'),
                    label: version == null ? 'Thử lại' : 'Xác nhận và tiếp tục',
                    busy: _busy,
                    onPressed: version == null || checked ? () => _submit(version) : null,
                  ),
                  TextButton(
                    key: const Key('terms.later'),
                    onPressed: _busy ? null : () => context.go('/me'),
                    child: const Text('Để sau'),
                  ),
                  const Text(
                    'Bạn vẫn có thể quản lý tài khoản, đăng xuất hoặc xoá tài khoản trong tab Tôi.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
