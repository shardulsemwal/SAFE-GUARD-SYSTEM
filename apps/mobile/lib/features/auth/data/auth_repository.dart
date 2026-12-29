import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'google_credentials.dart';

// Phone verification is intentionally unavailable until OTP integration is approved.
const bool phoneVerificationEnabled = false;

enum PhoneVerificationStatus { unverified }

class VerificationEmailCooldown extends ChangeNotifier {
  DateTime? _until;
  Timer? _timer;
  bool _inFlight = false;
  int get remainingSeconds {
    final milliseconds = _until?.difference(DateTime.now()).inMilliseconds ?? 0;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  bool get canSend => !_inFlight && remainingSeconds == 0;

  Future<bool> send(Future<void> Function() operation) async {
    if (!canSend) return false;
    _inFlight = true;
    _until = DateTime.now().add(const Duration(seconds: 60));
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (remainingSeconds == 0) timer.cancel();
      notifyListeners();
    });
    notifyListeners();
    try {
      await operation();
      return true;
    } finally {
      _inFlight = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final verificationEmailCooldownProvider = Provider<VerificationEmailCooldown>((
  ref,
) {
  final cooldown = VerificationEmailCooldown();
  ref.onDispose(cooldown.dispose);
  return cooldown;
});

class AuthSession {
  const AuthSession({
    required this.email,
    required this.verified,
    this.name,
    this.googleLinked = false,
  });
  final String email;
  final bool verified;
  final String? name;
  final bool googleLinked;
}

abstract class AuthRepository {
  Stream<AuthSession?> sessions();
  Future<void> login(String email, String password);
  Future<void> signInWithGoogle();
  Future<void> linkGoogle();
  Future<void> register(String name, String email, String password);
  Future<void> reset(String email);
  Future<void> resend();
  Future<void> refresh();
  Future<void> logout();
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this.auth, this.cooldown, this.google);
  final FirebaseAuth auth;
  final VerificationEmailCooldown cooldown;
  final GoogleCredentialSource google;
  AuthSession? _session(User? user) => user == null
      ? null
      : AuthSession(
          email: user.email ?? '',
          verified: user.emailVerified,
          name: user.displayName,
          googleLinked: user.providerData.any(
            (p) => p.providerId == 'google.com',
          ),
        );
  @override
  Stream<AuthSession?> sessions() => auth.userChanges().map(_session);
  @override
  Future<void> login(String email, String password) async {
    await auth.signInWithEmailAndPassword(email: email, password: password);
  }

  @override
  Future<void> signInWithGoogle() async {
    if (auth.currentUser != null) throw StateError('Already signed in');
    final credential = await google.credential();
    if (auth.currentUser != null) throw StateError('Session changed');
    await auth.signInWithCredential(credential);
  }

  @override
  Future<void> linkGoogle() async {
    final user = auth.currentUser;
    if (user == null || !user.emailVerified) {
      throw StateError('Verified session required');
    }
    final credential = await google.credential();
    if (auth.currentUser?.uid != user.uid) throw StateError('Session changed');
    await user.linkWithCredential(credential);
    await user.reload();
  }

  @override
  Future<void> register(String name, String email, String password) async {
    final credential = await auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    await credential.user?.updateDisplayName(name);
    final user = credential.user;
    if (user != null) await cooldown.send(user.sendEmailVerification);
  }

  @override
  Future<void> reset(String email) => auth.sendPasswordResetEmail(email: email);
  @override
  Future<void> resend() async {
    final user = auth.currentUser;
    if (user == null) throw StateError('No signed-in user');
    await cooldown.send(user.sendEmailVerification);
  }

  @override
  Future<void> refresh() async {
    await auth.currentUser?.reload();
  }

  @override
  Future<void> logout() async {
    await auth.signOut();
    try {
      await google.signOut();
    } catch (_) {
      // Firebase is signed out even if native Google cleanup fails.
    }
  }
}

final googleCredentialSourceProvider = Provider<GoogleCredentialSource>(
  (ref) => GoogleSignInCredentialSource(GoogleSignIn.instance),
);
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => FirebaseAuthRepository(
    FirebaseAuth.instance,
    ref.watch(verificationEmailCooldownProvider),
    ref.watch(googleCredentialSourceProvider),
  ),
);
final authSessionProvider = StreamProvider<AuthSession?>(
  (ref) => ref.watch(authRepositoryProvider).sessions(),
);

String authError(Object error) {
  if (error is GoogleSignInException) {
    if (error.code == GoogleSignInExceptionCode.canceled) {
      return 'Google sign-in cancelled.';
    }
    return 'Unable to connect to Google. Check your connection and try again.';
  }
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'network-request-failed':
        return 'Connection unavailable. Check your internet and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait and try again.';
      case 'weak-password':
        return 'Choose a stronger password.';
      case 'email-already-in-use':
        return 'Unable to create this account. Try signing in or resetting your password.';
      case 'account-exists-with-different-credential':
      case 'credential-already-in-use':
      case 'provider-already-linked':
        return 'Unable to link this sign-in method. Sign in to the existing account and try again.';
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return 'Unable to sign in. Check your details and try again.';
    }
  }
  return 'Something went wrong. Please try again.';
}
