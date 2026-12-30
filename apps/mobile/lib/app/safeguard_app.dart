import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/firebase/firebase_initialization_provider.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/presentation/auth_screens.dart';
import '../features/contacts/data/contacts_repository.dart';
import '../features/contacts/presentation/contacts_page.dart';
import '../features/profile/profile_page.dart';
import '../features/shell/presentation/dashboard_shell.dart';
import '../features/shell/presentation/firebase_initialization_screens.dart';
import '../features/verification/verification_controller.dart';
import '../features/verification/verification_screen.dart';
import '../features/sos/synthetic_queue_engine.dart';
import '../features/sos/synthetic_queue_widgets.dart';

String? authRedirect(String path, AuthSession? session) {
  final public = path == '/login' || path == '/register' || path == '/reset';
  if (session == null) return public ? null : '/login';
  if (!session.verified) return path == '/verify' ? null : '/verify';
  return public || path == '/verify' || path == '/' ? '/dashboard' : null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final verification = ref.watch(verificationControllerProvider);
  final refresh = ValueNotifier<AuthSession?>(
    ref.read(authSessionProvider).value,
  );
  ref.listen(authSessionProvider, (_, next) => refresh.value = next.value);
  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: Listenable.merge([refresh, verification]),
    redirect: (context, state) {
      final path = state.uri.path;
      final session = ref.read(authSessionProvider).value;
      final auth = authRedirect(path, session);
      if (auth != null) return auth;
      if (session != null && session.verified && verification.visible) {
        return path == '/emergency-verification'
            ? null
            : '/emergency-verification';
      }
      if (path == '/emergency-verification') return '/welcome';
      return null;
    },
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
      GoRoute(
        path: '/emergency-verification',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: const EmergencyVerificationScreen(),
        ),
      ),
      ShellRoute(
        pageBuilder: (context, state, child) => NoTransitionPage(
          key: state.pageKey,
          child: DashboardShell(path: state.uri.path, child: child),
        ),
        routes: [
          GoRoute(path: '/welcome', builder: (_, _) => const DashboardHome()),
          GoRoute(
            path: '/contacts',
            builder: (_, _) => const ContactsPage(),
            routes: [
              GoRoute(path: 'new', builder: (_, _) => const ContactFormPage()),
              GoRoute(
                path: ':id/edit',
                builder: (_, state) => ContactFormPage(
                  id: state.pathParameters['id'],
                  initial: state.extra is ContactRecord
                      ? state.extra as ContactRecord
                      : null,
                ),
              ),
            ],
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
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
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
          data: (_) {
            final application = MaterialApp.router(
              title: 'SafeGuard',
              debugShowCheckedModeBanner: false,
              theme: theme,
              routerConfig: ref.watch(routerProvider),
            );
            final engine = ref.watch(syntheticQueueEngineProvider);
            return kDebugMode && engine != null
                ? SyntheticQueueBinding(engine: engine, child: application)
                : application;
          },
        );
      },
    );
  }
}
