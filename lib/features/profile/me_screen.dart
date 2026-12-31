import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/links.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_controller.dart';
import '../safety/restrictions.dart';
import 'visited_card.dart';

/// The "Tôi" tab: profile header, visited provinces, account actions.
class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final router = GoRouter.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Đăng xuất?'),
        content: const Text('Bạn sẽ cần đăng nhập lại để xem các chuyến đi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('logout.confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(authControllerProvider.notifier).logout();
    router.go('/login');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authControllerProvider).value;
    if (me == null) return const Scaffold(body: SizedBox.shrink());
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        title: const Text(
          'Tôi',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.surfaceSoft, AppColors.surface],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.cardShadows,
            ),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.brandGradient,
                  ),
                  child: CircleAvatar(
                    radius: 34,
                    backgroundColor: AppColors.surface,
                    child: UserAvatar(name: me.displayName, url: me.avatarUrl, radius: 32),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        me.displayName,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        me.email,
                        style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  key: const Key('me.edit'),
                  tooltip: 'Sửa hồ sơ',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.blue,
                    side: const BorderSide(color: AppColors.border),
                  ),
                  onPressed: () => context.go('/me/edit'),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const VisitedProvincesCard(),
          const SizedBox(height: 16),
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
                  ListTile(
                    leading: const _SettingsIcon(icon: Icons.lock_outline),
                    title: Text(
                      me.hasPassword ? 'Đổi mật khẩu' : 'Đặt mật khẩu',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
                    onTap: () => context.go('/me/password'),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const _SettingsIcon(icon: Icons.description_outlined),
                    title: const Text(
                      'Điều khoản sử dụng',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      me.hasAcceptedTerms
                          ? 'Đã đồng ý phiên bản ${me.acceptedTermsVersion}'
                          : 'Chưa đồng ý',
                    ),
                    trailing: Icon(
                      me.hasAcceptedTerms ? Icons.open_in_new : Icons.chevron_right,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    onTap: () {
                      if (me.hasAcceptedTerms) {
                        openPublicPage(context, ref, '/terms');
                      } else {
                        context.go('/terms');
                      }
                    },
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const _SettingsIcon(icon: Icons.privacy_tip_outlined),
                    title: const Text(
                      'Chính sách quyền riêng tư',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18, color: AppColors.textMuted),
                    onTap: () => openPublicPage(context, ref, '/privacy'),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const _SettingsIcon(icon: Icons.block),
                    title: const Text(
                      'Người đã chặn',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
                    onTap: () => showRestrictions(context),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const _SettingsIcon(icon: Icons.logout),
                    title: const Text('Đăng xuất', style: TextStyle(fontWeight: FontWeight.w600)),
                    onTap: () => _logout(context, ref),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.dangerBorder),
              boxShadow: AppColors.cardShadows,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: ListTile(
                leading: _SettingsIcon(
                  icon: Icons.delete_forever_outlined,
                  color: theme.colorScheme.error,
                  background: AppColors.dangerBg,
                ),
                title: Text(
                  'Xoá tài khoản',
                  style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600),
                ),
                trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
                onTap: () => context.go('/me/delete'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsIcon extends StatelessWidget {
  const _SettingsIcon({
    required this.icon,
    this.color = AppColors.blue,
    this.background = AppColors.surfaceSoft,
  });

  final IconData icon;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, size: 18, color: color),
    );
  }
}
