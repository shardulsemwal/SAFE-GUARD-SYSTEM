import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/app/safeguard_app.dart';
import 'package:safeguard/core/firebase/firebase_initialization_provider.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/contacts/data/contacts_repository.dart';
import 'package:safeguard/features/profile/profile_page.dart';

class DashboardProfileApi extends ProfileApi {
  DashboardProfileApi() : super(Dio(), () async => 'fake-token');
  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? data,
  ]) async => {
    'phoneE164': '+919876543210',
    'phoneVerificationStatus': 'unverified',
  };
}

class EmptyContacts extends Fake implements ContactsRepository {
  @override
  Future<ContactPageResult> list({String? pageToken}) async =>
      const ContactPageResult([], null);
  @override
  Future<bool> hasPending() async => false;
}

void main() {
  testWidgets('dashboard fits a compact screen with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.com', verified: true),
            ),
          ),
          profileApiProvider.overrideWithValue(DashboardProfileApi()),
          contactsRepositoryProvider.overrideWithValue(EmptyContacts()),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to SafeGuard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('dashboard routes stay protected by email verification', () {
    const pending = AuthSession(email: 'test@example.com', verified: false);
    for (final path in ['/welcome', '/contacts', '/alerts', '/profile']) {
      expect(authRedirect(path, null), '/login');
      expect(authRedirect(path, pending), '/verify');
    }
  });

  testWidgets('dashboard navigation is honest and retains profile access', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(
                email: 'test@example.com',
                verified: true,
                name: 'Asha Example',
                googleLinked: true,
              ),
            ),
          ),
          profileApiProvider.overrideWithValue(DashboardProfileApi()),
          contactsRepositoryProvider.overrideWithValue(EmptyContacts()),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Hello, Asha'), findsOneWidget);
    expect(find.text('Safety features inactive'), findsOneWidget);
    final sos = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'SOS · Not available yet'),
    );
    expect(sos.onPressed, isNull);
    await tester.tap(find.text('Contacts').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Saved contacts cannot receive alerts yet'),
      findsOneWidget,
    );
    await tester.tap(find.text('Alerts').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This screen does not show emergency activity'),
      findsOneWidget,
    );
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('Phone status: unverified'), findsOneWidget);
    expect(find.text('Google account linked'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Hello, Asha'), findsOneWidget);
  });
}
