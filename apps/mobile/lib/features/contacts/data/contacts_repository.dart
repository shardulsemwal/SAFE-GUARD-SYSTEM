import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ContactDraft {
  const ContactDraft({
    required this.name,
    required this.relationship,
    required this.email,
    required this.phoneE164,
  });
  final String name, relationship, email;
  final String? phoneE164;
  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'relationship': relationship.trim(),
    'email': email.trim().toLowerCase(),
    'phoneE164': phoneE164,
  };
}

class ContactRecord {
  const ContactRecord({
    required this.id,
    required this.name,
    required this.relationship,
    required this.email,
    required this.phoneE164,
    required this.consentStatus,
    required this.emailStatus,
  });
  factory ContactRecord.fromJson(Map<String, dynamic> json) => ContactRecord(
    id: json['id'] as String,
    name: json['name'] as String,
    relationship: json['relationship'] as String,
    email: json['email'] as String,
    phoneE164: json['phoneE164'] as String?,
    consentStatus: json['consentStatus'] as String,
    emailStatus: json['emailReachabilityStatus'] as String,
  );
  final String id, name, relationship, email, consentStatus, emailStatus;
  final String? phoneE164;
}

class ContactPageResult {
  const ContactPageResult(this.contacts, this.nextPageToken);
  final List<ContactRecord> contacts;
  final String? nextPageToken;
}

abstract interface class ContactsRepository {
  Future<ContactPageResult> list({String? pageToken});
  Future<ContactRecord> get(String id);
  Future<bool> hasPending();
  Future<bool> create(ContactDraft draft);
  Future<bool> retryPending();
  Future<void> discardPending();
  Future<bool> update(String id, ContactDraft draft);
  Future<void> delete(String id);
}

class PendingContactExists implements Exception {}

class RemoteContactsRepository implements ContactsRepository {
  RemoteContactsRepository(this.dio, this.auth, this.storage, {String? baseUrl})
    : baseUrl = baseUrl ?? const String.fromEnvironment('API_BASE_URL');
  final Dio dio;
  final FirebaseAuth auth;
  final FlutterSecureStorage storage;
  final String baseUrl;

  User _user() => auth.currentUser ?? (throw StateError('Session unavailable'));
  String _key(String uid) => 'safeguard.contact.create.$uid';
  String get _base {
    final value = baseUrl;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw StateError('Secure server unavailable');
    }
    return '$value/api/v1/contacts';
  }

  Future<Response<Map<String, dynamic>>> _request(
    String method,
    String suffix, {
    Object? data,
    Map<String, dynamic>? query,
    String? idempotencyKey,
    String? expectedUid,
  }) async {
    final user = _user();
    if (expectedUid != null && user.uid != expectedUid) {
      throw StateError('Session changed');
    }
    final token = await user.getIdToken(true);
    if (token == null || auth.currentUser?.uid != user.uid) {
      throw StateError('Session changed');
    }
    return dio.request<Map<String, dynamic>>(
      '$_base$suffix',
      data: data,
      queryParameters: query,
      options: Options(
        method: method,
        headers: {
          'Authorization': 'Bearer $token',
          'Idempotency-Key': ?idempotencyKey,
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        followRedirects: false,
      ),
    );
  }

  String _uuid() {
    final random = Random.secure();
    final b = List<int>.generate(16, (_) => random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  Future<ContactPageResult> list({String? pageToken}) async {
    final data = (await _request(
      'GET',
      '',
      query: {'pageToken': ?pageToken},
    )).data!;
    return ContactPageResult(
      (data['contacts'] as List)
          .map(
            (e) => ContactRecord.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      data['nextPageToken'] as String?,
    );
  }

  @override
  Future<ContactRecord> get(String id) async => ContactRecord.fromJson(
    Map<String, dynamic>.from(
      (await _request('GET', '/$id')).data!['contact'] as Map,
    ),
  );
  @override
  Future<bool> hasPending() async =>
      await storage.read(key: _key(_user().uid)) != null;
  @override
  Future<bool> create(ContactDraft draft) async {
    final uid = _user().uid;
    final key = _key(uid);
    final previous = await storage.read(key: key);
    final payload = draft.toJson();
    if (previous != null) {
      final saved = Map<String, dynamic>.from(jsonDecode(previous) as Map);
      if (jsonEncode(saved['payload']) != jsonEncode(payload)) {
        throw PendingContactExists();
      }
      return _sendPending(uid, saved);
    }
    final saved = {'key': _uuid(), 'payload': payload};
    await storage.write(key: key, value: jsonEncode(saved));
    return _sendPending(uid, saved);
  }

  Future<bool> _sendPending(String uid, Map<String, dynamic> saved) async {
    try {
      final response = await _request(
        'POST',
        '',
        data: saved['payload'],
        idempotencyKey: saved['key'] as String,
        expectedUid: uid,
      );
      await storage.delete(key: _key(uid));
      return response.data?['sharedPhone'] == true;
    } on DioException catch (error) {
      final data = error.response?.data;
      final code = data is Map && data['error'] is Map
          ? data['error']['code']
          : null;
      if (error.response?.statusCode == 422 || code == 'DUPLICATE_EMAIL') {
        await storage.delete(key: _key(uid));
      }
      rethrow;
    }
  }

  @override
  Future<bool> retryPending() async {
    final uid = _user().uid;
    final value = await storage.read(key: _key(uid));
    if (value == null) throw StateError('No pending contact');
    return _sendPending(
      uid,
      Map<String, dynamic>.from(jsonDecode(value) as Map),
    );
  }

  @override
  Future<void> discardPending() => storage.delete(key: _key(_user().uid));
  @override
  Future<bool> update(String id, ContactDraft draft) async =>
      (await _request(
        'PATCH',
        '/$id',
        data: draft.toJson(),
      )).data?['sharedPhone'] ==
      true;
  @override
  Future<void> delete(String id) async {
    await _request('DELETE', '/$id');
  }
}

final contactsRepositoryProvider = Provider<ContactsRepository>(
  (ref) => RemoteContactsRepository(
    Dio(),
    FirebaseAuth.instance,
    const FlutterSecureStorage(),
  ),
);

String contactError(Object error) {
  if (error is PendingContactExists) {
    return 'A previous save is pending. Retry or discard it before adding another contact.';
  }
  if (error is DioException) {
    final data = error.response?.data;
    final code = data is Map
        ? (data['error'] is Map ? data['error']['code'] : null)
        : null;
    if (code == 'DUPLICATE_EMAIL') {
      return 'A contact with this email already exists.';
    }
    if (code == 'IDEMPOTENCY_KEY_REUSED') {
      return 'This pending save can no longer be retried. Discard it and try again.';
    }
    if (code == 'CONTACT_REVOKE_REQUIRED') {
      return 'This contact has active consent or guardian access. Revoke it before making this change.';
    }
    if (error.response?.statusCode == 422) {
      return 'Check the contact details and try again.';
    }
  }
  return 'Could not complete the request. Check your connection and try again.';
}
