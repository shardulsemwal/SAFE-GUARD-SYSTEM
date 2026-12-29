import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/firebase/firebase_initialization_provider.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/presentation/auth_screens.dart';
import '../features/profile/profile_page.dart';
import '../features/shell/presentation/dashboard_shell.dart';
import '../features/shell/presentation/firebase_initialization_screens.dart';

String? authRedirect(String path, AuthSession? session) {
  final public = path == '/login' || path == '/register' || path == '/reset';
  if (session == null) return public ? null : '/login';
  if (!session.verified) return path == '/verify' ? null : '/verify';
  return public || path == '/verify' || path == '/' ? '/dashboard' : null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(authSessionProvider).value;
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) => authRedirect(state.uri.path, session),
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const FirebaseInitializationLoadingScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const AuthPage(mode: 'login'),
      ),
      GoRoute(
        path: '/register',
        builder: (_, _) => const AuthPage(mode: 'register'),
      ),
      GoRoute(
        path: '/reset',
        builder: (_, _) => const AuthPage(mode: 'reset'),
      ),
      GoRoute(path: '/verify', builder: (_, _) => const VerificationPage()),
      GoRoute(path: '/dashboard', builder: (_, _) => const ProfilePage()),
      ShellRoute(
        builder: (context, state, child) =>
            DashboardShell(path: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/welcome', builder: (_, _) => const DashboardHome()),
          GoRoute(
            path: '/contacts',
            builder: (_, _) => const UnavailableSafetyPage.contacts(),
          ),
          GoRoute(
            path: '/alerts',
            builder: (_, _) => const UnavailableSafetyPage.alerts(),
          ),
          GoRoute(
            path: '/profile',
            builder: (_, _) => const ProfilePage(inShell: true),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class SafeGuardApp extends ConsumerWidget {
  const SafeGuardApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initialization = ref.watch(firebaseInitializationProvider);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00695C)),
      useMaterial3: true,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
    return initialization.when(
      loading: () => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: const FirebaseInitializationLoadingScreen(),
      ),
      error: (_, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: const FirebaseInitializationErrorScreen(),
      ),
      data: (_) {
        final session = ref.watch(authSessionProvider);
        return session.when(
          loading: () => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: const FirebaseInitializationLoadingScreen(),
          ),
          error: (_, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: Scaffold(
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Unable to restore your session.'),
                    TextButton(
                      onPressed: () => ref.invalidate(authSessionProvider),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          data: (_) => MaterialApp.router(
            title: 'SafeGuard',
            debugShowCheckedModeBanner: false,
            theme: theme,
            routerConfig: ref.watch(routerProvider),
          ),
        );
      },
    );
  }
}
