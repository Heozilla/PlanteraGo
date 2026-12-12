import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/links.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_controller.dart';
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
      appBar: AppBar(title: const Text('Tôi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              UserAvatar(name: me.displayName, url: me.avatarUrl, radius: 34),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me.displayName, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(me.email, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              IconButton.filledTonal(
                key: const Key('me.edit'),
                tooltip: 'Sửa hồ sơ',
                onPressed: () => context.go('/me/edit'),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const VisitedProvincesCard(),
          const SizedBox(height: 20),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(me.hasPassword ? 'Đổi mật khẩu' : 'Đặt mật khẩu'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/me/password'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Chính sách quyền riêng tư'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () =>
                      ref.read(linkOpenerProvider).open(Uri.parse('$publicWebUrl/privacy')),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Đăng xuất'),
                  onTap: () => _logout(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
              title: Text('Xoá tài khoản', style: TextStyle(color: theme.colorScheme.error)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/me/delete'),
            ),
          ),
        ],
      ),
    );
  }
}
