import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safeguard/app/safeguard_app.dart';
import 'package:safeguard/core/firebase/firebase_initialization_provider.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/auth/presentation/auth_screens.dart';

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
}
