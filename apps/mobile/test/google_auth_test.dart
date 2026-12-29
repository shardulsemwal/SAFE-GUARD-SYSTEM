import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/auth/data/google_credentials.dart';
import 'package:safeguard/features/auth/presentation/auth_screens.dart';

class FakeGoogle extends Fake implements GoogleCredentialSource {
  Object? failure;
  Completer<OAuthCredential>? pendingCredential;
  int credentialCalls = 0;
  int signOutCalls = 0;
  @override
  Future<OAuthCredential> credential() async {
    credentialCalls++;
    if (failure != null) throw failure!;
    if (pendingCredential != null) return pendingCredential!.future;
    return GoogleAuthProvider.credential(idToken: 'fake-token');
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

class FakeFirebase extends Fake implements FirebaseAuth {
  User? user;
  int googleSignIns = 0;
  int signOuts = 0;
  @override
  User? get currentUser => user;
  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    googleSignIns++;
    return FakeUserCredential();
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
  }
}

class FakeUserCredential extends Fake implements UserCredential {}

class FakeUser extends Fake implements User {
  FakeUser({this.verified = true});
  final bool verified;
  int links = 0;
  int reloads = 0;
  Object? linkFailure;
  @override
  String get uid => 'existing-uid';
  @override
  bool get emailVerified => verified;
  @override
  Future<UserCredential> linkWithCredential(AuthCredential credential) async {
    links++;
    if (linkFailure != null) throw linkFailure!;
    return FakeUserCredential();
  }

  @override
  Future<void> reload() async {
    reloads++;
  }
}

class PendingAuth extends Fake implements AuthRepository {
  final pending = Completer<void>();
  int calls = 0;
  @override
  Future<void> signInWithGoogle() {
    calls++;
    return pending.future;
  }
}

void main() {
  late FakeFirebase firebase;
  late FakeGoogle google;
  late VerificationEmailCooldown cooldown;
  late FirebaseAuthRepository repository;
  setUp(() {
    firebase = FakeFirebase();
    google = FakeGoogle();
    cooldown = VerificationEmailCooldown();
    repository = FirebaseAuthRepository(firebase, cooldown, google);
  });
  tearDown(() => cooldown.dispose());

  test('Google sign-in uses Firebase credential when signed out', () async {
    await repository.signInWithGoogle();
    expect(google.credentialCalls, 1);
    expect(firebase.googleSignIns, 1);
  });
  test('sign-in cannot replace an existing session', () async {
    firebase.user = FakeUser();
    await expectLater(repository.signInWithGoogle(), throwsStateError);
    expect(google.credentialCalls, 0);
  });
  test(
    'explicit linking keeps the current user and never signs into another',
    () async {
      final user = FakeUser();
      firebase.user = user;
      await repository.linkGoogle();
      expect(firebase.currentUser?.uid, 'existing-uid');
      expect(user.links, 1);
      expect(user.reloads, 1);
      expect(firebase.googleSignIns, 0);
    },
  );
  test('linking requires a verified signed-in user', () async {
    firebase.user = FakeUser(verified: false);
    await expectLater(repository.linkGoogle(), throwsStateError);
    expect(google.credentialCalls, 0);
  });
  test('linking rejects a session change while Google is open', () async {
    firebase.user = FakeUser();
    google.pendingCredential = Completer<OAuthCredential>();
    final result = repository.linkGoogle();
    firebase.user = null;
    google.pendingCredential!.complete(
      GoogleAuthProvider.credential(idToken: 'fake-token'),
    );
    await expectLater(result, throwsStateError);
    expect(firebase.googleSignIns, 0);
  });
  test('a linked credential conflict does not switch accounts', () async {
    final user = FakeUser()
      ..linkFailure = FirebaseAuthException(code: 'credential-already-in-use');
    firebase.user = user;
    await expectLater(
      repository.linkGoogle(),
      throwsA(isA<FirebaseAuthException>()),
    );
    expect(firebase.currentUser?.uid, 'existing-uid');
    expect(firebase.googleSignIns, 0);
  });
  test('network errors are shown without provider details', () {
    expect(
      authError(FirebaseAuthException(code: 'network-request-failed')),
      contains('Connection unavailable'),
    );
  });
  test('cancellation does not sign into Firebase', () async {
    google.failure = const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );
    await expectLater(
      repository.signInWithGoogle(),
      throwsA(isA<GoogleSignInException>()),
    );
    expect(firebase.googleSignIns, 0);
    expect(authError(google.failure!), 'Google sign-in cancelled.');
  });
  test('credential conflicts use a generic message', () {
    final error = FirebaseAuthException(code: 'credential-already-in-use');
    expect(authError(error), contains('Unable to link'));
  });
  test('sign out clears both Firebase and Google sessions', () async {
    await repository.logout();
    expect(firebase.signOuts, 1);
    expect(google.signOutCalls, 1);
  });
  for (final mode in ['login', 'register']) {
    testWidgets(
      '$mode offers Google sign-in and blocks duplicate submissions',
      (tester) async {
        final fake = PendingAuth();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fake)],
            child: MaterialApp(home: AuthPage(mode: mode)),
          ),
        );
        await tester.ensureVisible(find.text('Continue with Google'));
        await tester.tap(find.text('Continue with Google'));
        await tester.pump();
        expect(fake.calls, 1);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Continue with Google'),
              )
              .onPressed,
          isNull,
        );
        fake.pending.complete();
        await tester.pumpAndSettle();
      },
    );
  }
}
