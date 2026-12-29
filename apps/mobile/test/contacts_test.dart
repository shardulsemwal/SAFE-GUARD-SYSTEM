import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/app/safeguard_app.dart';
import 'package:safeguard/core/firebase/firebase_initialization_provider.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/contacts/data/contacts_repository.dart';
import 'package:safeguard/features/profile/profile_page.dart';

class FakeAuth extends Fake implements FirebaseAuth {
  User? user = FakeUser('alice');
  @override
  User? get currentUser => user;
}

class FakeUser extends Fake implements User {
  FakeUser(this.id);
  final String id;
  @override
  String get uid => id;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'fake-token';
}

class FakeProfile extends ProfileApi {
  FakeProfile() : super(Dio(), () async => 'fake-token');
  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? data,
  ]) async => {'phoneE164': null};
}

class FakeContacts extends Fake implements ContactsRepository {
  final save = Completer<bool>();
  int createCalls = 0;
  final records = <ContactRecord>[];
  @override
  Future<ContactPageResult> list({String? pageToken}) async =>
      ContactPageResult(List.of(records), null);
  @override
  Future<bool> hasPending() async => false;
  @override
  Future<bool> create(ContactDraft draft) {
    createCalls++;
    return save.future;
  }

  @override
  Future<bool> update(String id, ContactDraft draft) async {
    final old = records.singleWhere((item) => item.id == id);
    records[records.indexOf(old)] = ContactRecord(
      id: id,
      name: draft.name,
      relationship: draft.relationship,
      email: draft.email,
      phoneE164: draft.phoneE164,
      consentStatus: old.consentStatus,
      emailStatus: old.emailStatus,
    );
    return false;
  }

  @override
  Future<void> delete(String id) async {
    records.removeWhere((item) => item.id == id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('session refresh keeps contacts open and sign out protects it', (
    tester,
  ) async {
    final sessions = StreamController<AuthSession?>();
    addTearDown(sessions.close);
    final contacts = FakeContacts();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith((ref) => sessions.stream),
          profileApiProvider.overrideWithValue(FakeProfile()),
          contactsRepositoryProvider.overrideWithValue(contacts),
        ],
        child: const SafeGuardApp(),
      ),
    );
    sessions.add(const AuthSession(email: 'test@example.test', verified: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts').last);
    await tester.pumpAndSettle();
    expect(find.text('Add contact'), findsOneWidget);
    sessions.add(const AuthSession(email: 'test@example.test', verified: true));
    await tester.pumpAndSettle();
    expect(find.text('Add contact'), findsOneWidget);
    expect(find.text('Complete your profile'), findsNothing);
    sessions.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  test(
    'secure pending create is reused after interruption and isolated by user',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final auth = FakeAuth();
      final dio = Dio();
      final keys = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            keys.add(options.headers['Idempotency-Key'] as String);
            if (keys.length == 1) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                ),
              );
            } else {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: <String, dynamic>{'sharedPhone': false},
                ),
              );
            }
          },
        ),
      );
      const storage = FlutterSecureStorage();
      const draft = ContactDraft(
        name: 'Test',
        relationship: 'Friend',
        email: 'test@example.test',
        phoneE164: null,
      );
      final first = RemoteContactsRepository(
        dio,
        auth,
        storage,
        baseUrl: 'https://example.test',
      );
      await expectLater(first.create(draft), throwsA(isA<DioException>()));
      expect(await first.hasPending(), isTrue);
      auth.user = FakeUser('bob');
      expect(await first.hasPending(), isFalse);
      auth.user = FakeUser('alice');
      final restored = RemoteContactsRepository(
        dio,
        auth,
        storage,
        baseUrl: 'https://example.test',
      );
      expect(await restored.retryPending(), isFalse);
      expect(keys[0], keys[1]);
      expect(await restored.hasPending(), isFalse);
    },
  );

  testWidgets('contact form validates and prevents duplicate saves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final contacts = FakeContacts();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.test', verified: true),
            ),
          ),
          profileApiProvider.overrideWithValue(FakeProfile()),
          contactsRepositoryProvider.overrideWithValue(contacts),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('No contacts saved yet'), findsOneWidget);
    await tester.tap(find.text('Add contact'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save contact'));
    await tester.tap(find.text('Save contact'));
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Test Person',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Relationship'),
      'Friend',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'test@example.test',
    );
    await tester.ensureVisible(find.text('Save contact'));
    await tester.tap(find.text('Save contact'));
    await tester.pump();
    expect(contacts.createCalls, 1);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Saving…'))
          .onPressed,
      isNull,
    );
    contacts.save.complete(true);
    await tester.pumpAndSettle();
    expect(
      find.text('Contact saved. Another contact uses this phone number.'),
      findsOneWidget,
    );
  });

  testWidgets('contact list supports edit and confirmed delete', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final contacts = FakeContacts()
      ..records.add(
        const ContactRecord(
          id: 'aaaaaaaaaaaaaaaaaaaa',
          name: 'Test Person',
          relationship: 'Friend',
          email: 'test@example.test',
          phoneE164: '+919876543210',
          consentStatus: 'pending',
          emailStatus: 'unverified',
        ),
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.test', verified: true),
            ),
          ),
          profileApiProvider.overrideWithValue(FakeProfile()),
          contactsRepositoryProvider.overrideWithValue(contacts),
        ],
        child: const SafeGuardApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts').last);
    await tester.pumpAndSettle();
    expect(find.text('Consent: pending · Email: unverified'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Edited Person',
    );
    await tester.tap(find.text('Save contact'));
    await tester.pumpAndSettle();
    expect(find.text('Edited Person'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No contacts saved yet'), findsOneWidget);
  });
}
