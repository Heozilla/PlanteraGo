import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/auth/data/models.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/profile/change_password_screen.dart';
import '../../features/profile/delete_account_screen.dart';
import '../../features/profile/edit_profile_screen.dart';
import '../../features/profile/me_screen.dart';
import '../../features/provinces/visited_map_screen.dart';
import '../../features/trips/trip_form_screen.dart';
import '../../features/trips/trips_list_screen.dart';
import '../../features/splash/splash_screen.dart';
import 'placeholder_screen.dart';

/// Routes that work without signing in.
const publicPaths = {'/splash', '/login', '/register', '/forgot'};

/// Where to send the user, or null to stay. Pure, so it is easy to test.
String? authRedirect(AsyncValue<Me?> auth, Uri location) {
  final path = location.path;
  if (path == '/splash') return null;
  if (!auth.hasValue) return null; // still restoring the session
  final signedIn = auth.value != null;
  if (!signedIn && !publicPaths.contains(path)) {
    return Uri(path: '/login', queryParameters: {'from': location.toString()}).toString();
  }
  if (signedIn && publicPaths.contains(path)) {
    return safeFrom(location.queryParameters['from']) ?? '/trips';
  }
  return null;
}

/// Only in-app paths are allowed as a return target (no `//host` or `https://`).
String? safeFrom(String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) return null;
  if (publicPaths.contains(Uri.parse(from).path)) return null;
  return from;
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AsyncValue<Me?>>(ref.read(authControllerProvider));
  ref.listen(authControllerProvider, (_, next) => auth.value = next);
  ref.onDispose(auth.dispose);

  final router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) => authRedirect(auth.value, state.uri),
    routes: [
      GoRoute(path: '/splash', builder: (context, state) => const _SplashGate()),
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginScreen(from: safeFrom(state.uri.queryParameters['from'])),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) =>
            RegisterScreen(from: safeFrom(state.uri.queryParameters['from'])),
      ),
      GoRoute(path: '/forgot', builder: (context, state) => const ForgotPasswordScreen()),
      GoRoute(
        path: '/join',
        builder: (context, state) => PlaceholderScreen(
          title: 'Tham gia chuyến đi',
          note: state.uri.queryParameters['code'] ?? state.uri.queryParameters['token'],
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trips',
                builder: (context, state) => const TripsListScreen(),
                routes: [
                  GoRoute(path: 'new', builder: (context, state) => const TripFormScreen()),
                  GoRoute(
                    path: ':id',
                    builder: (context, state) =>
                        _TripDetailPlaceholder(tripId: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) =>
                            TripFormScreen(tripId: state.pathParameters['id']),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/me',
                builder: (context, state) => const MeScreen(),
                routes: [
                  GoRoute(path: 'edit', builder: (context, state) => const EditProfileScreen()),
                  GoRoute(
                    path: 'password',
                    builder: (context, state) => const ChangePasswordScreen(),
                  ),
                  GoRoute(path: 'delete', builder: (context, state) => const DeleteAccountScreen()),
                  GoRoute(path: 'provinces', builder: (context, state) => const VisitedMapScreen()),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Shows the splash, then goes to trips or login once the session is known.
class _SplashGate extends ConsumerStatefulWidget {
  const _SplashGate();

  @override
  ConsumerState<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends ConsumerState<_SplashGate> {
  bool _animationDone = false;

  void _maybeLeave(AsyncValue<Me?> auth) {
    if (!_animationDone || !auth.hasValue || !mounted) return;
    context.go(auth.value != null ? '/trips' : '/login');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (_, next) => _maybeLeave(next));
    return SplashScreen(
      onFinished: () {
        _animationDone = true;
        _maybeLeave(ref.read(authControllerProvider));
      },
    );
  }
}

class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) =>
            shell.goBranch(index, initialLocation: index == shell.currentIndex),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.luggage_outlined),
            selectedIcon: Icon(Icons.luggage),
            label: 'Chuyến đi',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Tôi',
          ),
        ],
      ),
    );
  }
}

class _TripDetailPlaceholder extends StatelessWidget {
  const _TripDetailPlaceholder({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chuyến đi'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Lịch trình'),
              Tab(text: 'Bản đồ'),
              Tab(text: 'Thành viên'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Center(child: Text('Lịch trình · $tripId')),
            const Center(child: Text('Bản đồ')),
            const Center(child: Text('Thành viên')),
          ],
        ),
      ),
    );
  }
}
