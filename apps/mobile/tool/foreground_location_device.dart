// Standalone iPhone verification only. No Firebase, API, queue or normal router.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/location/location_card.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isIOS ||
      !const bool.fromEnvironment('SAFEGUARD_LOCATION_DEVICE_TEST')) {
    runApp(const MaterialApp(home: Text('Test mode unavailable')));
    return;
  }
  final sessions = StreamController<AuthSession?>()
    ..add(const AuthSession(email: '', verified: true));
  runApp(
    ProviderScope(
      overrides: [
        authSessionProvider.overrideWith((ref) {
          ref.onDispose(sessions.close);
          return sessions.stream;
        }),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff00695c)),
          scaffoldBackgroundColor: const Color(0xfff3f8f7),
        ),
        home: Scaffold(
          body: SafeArea(
            child: Consumer(
              builder: (context, ref, _) {
                final signedIn = ref.watch(authSessionProvider).value != null;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'SafeGuard · Location test',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text('Real device location · Simulated sign-in'),
                      const SizedBox(height: 20),
                      if (signedIn)
                        const LocationCard()
                      else
                        const Text('Signed out of the test session'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => sessions.add(
                          signedIn
                              ? null
                              : const AuthSession(email: '', verified: true),
                        ),
                        child: Text(
                          signedIn
                              ? 'Simulate sign-out'
                              : 'Restart test session',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
