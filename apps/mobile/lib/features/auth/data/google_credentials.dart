import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

abstract interface class GoogleCredentialSource {
  Future<OAuthCredential> credential();
  Future<void> signOut();
}

class GoogleSignInCredentialSource implements GoogleCredentialSource {
  GoogleSignInCredentialSource(this.google);
  final GoogleSignIn google;
  Future<void>? _initialization;

  Future<void> _initialize() => _initialization ??= google.initialize();

  @override
  Future<OAuthCredential> credential() async {
    await _initialize();
    final account = await google.authenticate();
    final token = account.authentication.idToken;
    if (token == null || token.isEmpty) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.providerConfigurationError,
      );
    }
    return GoogleAuthProvider.credential(idToken: token);
  }

  @override
  Future<void> signOut() async {
    await _initialize();
    await google.signOut();
  }
}
