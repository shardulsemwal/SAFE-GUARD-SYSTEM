import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/app/safeguard_app.dart';
import 'package:safeguard/core/firebase/firebase_initialization_provider.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/auth/presentation/auth_screens.dart';
import 'package:safeguard/features/profile/profile_page.dart';

class FakeProfileApi extends ProfileApi {
  FakeProfileApi({this.initialPhone}) : super(Dio(), () async => 'test-token');
  final String? initialPhone;
  final pendingSave = Completer<Map<String, dynamic>>();
  int saves = 0;

  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? data,
  ]) {
    if (method == 'PATCH') {
      saves++;
      return pendingSave.future;
    }
    return Future.value({
      'phoneE164': initialPhone,
      'phoneVerificationStatus': 'unverified',
    });
  }
}

void main() {
  test('validates input without disclosing accounts', () {
    expect(validateEmail('bad'), isNotNull);
    expect(validateEmail('test@example.com'), isNull);
    expect(validatePassword('short'), isNotNull);
    expect(validatePassword('long-enough'), isNull);
    expect(validateName(' '), isNotNull);
    expect(validateIndianPhone('98765 43210'), isNull);
    expect(validateIndianPhone('1234567890'), isNotNull);
    expect(validateIndianPhone('+919876543210'), isNotNull);
  });
  test(
    'verification requests cannot overlap or repeat during cooldown',
    () async {
      final cooldown = VerificationEmailCooldown();
      final pending = Completer<void>();
      var calls = 0;
      final first = cooldown.send(() {
        calls++;
        return pending.future;
      });
      expect(
        await cooldown.send(() async {
          calls++;
        }),
        isFalse,
      );
      pending.complete();
      expect(await first, isTrue);
      expect(cooldown.remainingSeconds, greaterThan(0));
      expect(
        await cooldown.send(() async {
          calls++;
        }),
        isFalse,
      );
      expect(calls, 1);
      cooldown.dispose();
    },
  );
  test('guards protected routes and restores verified sessions', () {
    const verified = AuthSession(email: 'test@example.com', verified: true);
    const unverified = AuthSession(email: 'test@example.com', verified: false);
    expect(authRedirect('/dashboard', null), '/login');
    expect(authRedirect('/dashboard', unverified), '/verify');
    expect(authRedirect('/login', verified), '/dashboard');
    expect(authRedirect('/dashboard', verified), isNull);
  });
  testWidgets('shows login for a signed-out session', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
  });

  testWidgets(
    'profile save shows progress and success without duplicate requests',
    (tester) async {
      final api = FakeProfileApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseInitializationProvider.overrideWith((ref) async {}),
            authSessionProvider.overrideWith(
              (ref) => Stream.value(
                const AuthSession(email: 'test@example.com', verified: true),
              ),
            ),
            profileApiProvider.overrideWithValue(api),
          ],
          child: const SafeGuardApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '9876543210');
      await tester.ensureVisible(find.text('Save phone number'));
      await tester.tap(find.text('Save phone number'));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(api.saves, 1);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Saving…'))
            .onPressed,
        isNull,
      );
      api.pendingSave.complete({
        'phoneE164': '+919876543210',
        'phoneVerificationStatus': 'unverified',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Phone number saved. It remains unverified.'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Phone number saved. It remains unverified.'),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'an unchanged normalized phone shows confirmation without a request',
    (tester) async {
      final api = FakeProfileApi(initialPhone: '+919876543210');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseInitializationProvider.overrideWith((ref) async {}),
            authSessionProvider.overrideWith(
              (ref) => Stream.value(
                const AuthSession(email: 'test@example.com', verified: true),
              ),
            ),
            profileApiProvider.overrideWithValue(api),
          ],
          child: const SafeGuardApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '98765 43210');
      await tester.ensureVisible(find.text('Save phone number'));
      await tester.tap(find.text('Save phone number'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.saves, 0);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Phone number already saved.'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('saving an empty number confirms removal', (tester) async {
    final api = FakeProfileApi(initialPhone: '+919876543210');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.com', verified: true),
            ),
          ),
          profileApiProvider.overrideWithValue(api),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '');
    await tester.ensureVisible(find.text('Save phone number'));
    await tester.tap(find.text('Save phone number'));
    await tester.pump();
    api.pendingSave.complete({
      'phoneE164': null,
      'phoneVerificationStatus': 'unverified',
    });
    await tester.pumpAndSettle();
    expect(find.text('Phone number removed from your profile.'), findsWidgets);
  });

  testWidgets('profile save failure retains input and shows an error', (
    tester,
  ) async {
    final api = FakeProfileApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.com', verified: true),
            ),
          ),
          profileApiProvider.overrideWithValue(api),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.ensureVisible(find.text('Save phone number'));
    await tester.tap(find.text('Save phone number'));
    await tester.pump();
    api.pendingSave.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to save your profile. Please try again.'),
      findsWidgets,
    );
    expect(find.text('9876543210'), findsOneWidget);
  });

  for (final label in ['Skip for now', 'Continue']) {
    testWidgets('$label opens the protected welcome screen without saving', (
      tester,
    ) async {
      final api = FakeProfileApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseInitializationProvider.overrideWith((ref) async {}),
            authSessionProvider.overrideWith(
              (ref) => Stream.value(
                const AuthSession(email: 'test@example.com', verified: true),
              ),
            ),
            profileApiProvider.overrideWithValue(api),
          ],
          child: const SafeGuardApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to SafeGuard'), findsOneWidget);
      expect(api.saves, 0);
    });
  }
}
