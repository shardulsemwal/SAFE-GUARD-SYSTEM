import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../verification/verification_controller.dart';

const _namespace = 'safeguard_synthetic_queue';
const _channel = MethodChannel('safeguard/synthetic_queue');
const _secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(
    storageNamespace: _namespace,
    resetOnError: false,
    migrateOnAlgorithmChange: false,
  ),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.unlocked_this_device,
    synchronizable: false,
  ),
);

String _randomHex(int bytes) {
  final random = Random.secure();
  return List.generate(
    bytes,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String newSyntheticUuid() {
  final random = Random.secure();
  final b = List<int>.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class SyntheticLocationFixture {
  const SyntheticLocationFixture({
    required this.capturedAt,
    this.source = 'current',
    this.precision = 'precise',
  }) : assert(source == 'current' || source == 'lastKnown'),
       assert(precision == 'precise' || precision == 'approximate');
  final DateTime capturedAt;
  final String source, precision;

  Map<String, Object> toMap() => {
    'latitude': 1,
    'longitude': 2,
    'accuracyMeters': 25,
    'capturedAt': DateTime.fromMillisecondsSinceEpoch(
      capturedAt.millisecondsSinceEpoch,
      isUtc: true,
    ).toIso8601String(),
    'source': source,
    'precision': precision,
  };
}

class SyntheticQueueRecord {
  const SyntheticQueueRecord({
    required this.sourceEventId,
    required this.clientEventId,
    required this.idempotencyKey,
    required this.activatedAt,
    required this.status,
    required this.attempts,
    required this.nextAttemptAt,
    required this.resolveRequested,
    this.serverId,
    this.location,
  });
  final String sourceEventId,
      clientEventId,
      idempotencyKey,
      activatedAt,
      status;
  bool get isManual => sourceEventId.startsWith('manual:');
  final int attempts, nextAttemptAt;
  final bool resolveRequested;
  final String? serverId;
  final Map<String, dynamic>? location;
  factory SyntheticQueueRecord.fromMap(Map<String, Object?> data) =>
      SyntheticQueueRecord(
        sourceEventId: data['source_event_id'] as String,
        clientEventId: data['client_event_id'] as String,
        idempotencyKey: data['idempotency_key'] as String,
        activatedAt: data['activated_at'] as String,
        status: data['status'] as String,
        attempts: data['attempts'] as int,
        nextAttemptAt: data['next_attempt_at'] as int,
        resolveRequested: data['resolve_requested'] == 1,
        serverId: data['server_id'] as String?,
        location: data['location_json'] == null
            ? null
            : jsonDecode(data['location_json'] as String)
                  as Map<String, dynamic>,
      );
}

abstract interface class SyntheticJournal {
  Future<SyntheticQueueRecord> enqueueManual(DateTime activatedAt);
  Future<SyntheticQueueRecord> enqueue(
    SyntheticVerificationResult result, {
    SyntheticLocationFixture? location,
  });
  Future<List<SyntheticQueueRecord>> list();
  Future<void> update(String eventId, Map<String, Object?> changes);
  Future<SyntheticQueueRecord?> prepareSubmission(String eventId, int now);
  Future<void> abortSubmission(String eventId);
  Future<void> requestResolution(String eventId);
  Future<void> retryNow(String eventId, int now);
  Future<void> recordFailure(String eventId, String status, int notBefore);
  Future<void> completeSubmission(
    String eventId,
    String serverId,
    bool resolved,
  );
  Future<void> close();
}

class SqlCipherSyntheticJournal implements SyntheticJournal {
  SqlCipherSyntheticJournal._(this._db, this._ownerUid);
  final Database _db;
  final String _ownerUid;
  static final Set<String> _openOwners = {};
  static Future<void> _keyLock = Future.value();
  static Future<SqlCipherSyntheticJournal> open(String ownerUid) async {
    if (!kDebugMode ||
        ownerUid.isEmpty ||
        ownerUid.length > 128 ||
        (!Platform.isIOS && !Platform.isAndroid)) {
      throw StateError('Synthetic queue unavailable');
    }
    if (_openOwners.contains(ownerUid)) {
      throw StateError('Synthetic journal already open');
    }
    _openOwners.add(ownerUid);
    final previous = _keyLock;
    final release = Completer<void>();
    _keyLock = release.future;
    await previous;
    try {
      final root = await getDatabasesPath();
      final directory = Directory('$root/safeguard_synthetic');
      await directory.create(recursive: true);
      if (Platform.isIOS) {
        await _channel.invokeMethod<void>('excludeFromBackup', directory.path);
      }
      const keyName = 'synthetic_queue_key_index';
      final encoded = await _secureStorage.read(key: keyName);
      final Map<String, dynamic> index;
      if (encoded == null) {
        if (directory.listSync().any((entity) => entity.path.endsWith('.db'))) {
          throw StateError('Existing encrypted queue key unavailable');
        }
        index = {};
      } else {
        final decoded = jsonDecode(encoded);
        if (decoded is! Map<String, dynamic>) {
          throw StateError('Secure key index unavailable');
        }
        index = decoded;
      }
      var entry = index[ownerUid];
      final newEntry = entry == null;
      if (entry == null) {
        entry = {'file': _randomHex(16), 'key': _randomHex(32)};
        index[ownerUid] = entry;
        final saved = jsonEncode(index);
        await _secureStorage.write(key: keyName, value: saved);
        // Android secure-storage uses asynchronous apply; this native barrier waits
        // for its dedicated data, wrapped-key and config preference files.
        if (Platform.isAndroid) {
          await _channel.invokeMethod<void>('flushKeyStore');
        }
        if (await _secureStorage.read(key: keyName) != saved) {
          throw StateError('Secure key unavailable');
        }
      }
      if (entry is! Map ||
          entry['file'] is! String ||
          entry['key'] is! String ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(entry['file'] as String)) {
        throw StateError('Invalid secure key index');
      }
      final key = entry['key'] as String;
      final file = File('${directory.path}/${entry['file']}.db');
      if (!newEntry && !await file.exists()) {
        throw StateError('Encrypted queue file unavailable');
      }
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
        throw StateError('Invalid secure key');
      }
      final db = await openDatabase(
        file.path,
        password: key,
        version: 2,
        onConfigure: (db) async {
          final version = await db.rawQuery('PRAGMA cipher_version');
          if (version.isEmpty || version.first.values.first == null) {
            throw StateError('Encrypted database unavailable');
          }
          final journalMode = await db.rawQuery('PRAGMA journal_mode = DELETE');
          if (journalMode.isEmpty ||
              journalMode.first.values.first.toString().toLowerCase() !=
                  'delete') {
            throw StateError('Durable journal mode unavailable');
          }
          await db.execute('PRAGMA synchronous = FULL');
          final synchronous = await db.rawQuery('PRAGMA synchronous');
          if (synchronous.isEmpty ||
              synchronous.first.values.first.toString() != '2') {
            throw StateError('Durable synchronization unavailable');
          }
        },
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE synthetic_queue (
          source_event_id TEXT NOT NULL UNIQUE,
          client_event_id TEXT PRIMARY KEY,
          idempotency_key TEXT NOT NULL UNIQUE,
          activated_at TEXT NOT NULL,
          status TEXT NOT NULL,
          attempts INTEGER NOT NULL DEFAULT 0,
          next_attempt_at INTEGER NOT NULL DEFAULT 0,
          resolve_requested INTEGER NOT NULL DEFAULT 0,
          server_id TEXT,
          location_json TEXT
        )''');
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(synthetic_queue)',
            );
            if (!columns.any((column) => column['name'] == 'location_json')) {
              await db.execute(
                'ALTER TABLE synthetic_queue ADD COLUMN location_json TEXT',
              );
            }
          }
        },
      );
      return SqlCipherSyntheticJournal._(db, ownerUid);
    } catch (_) {
      _openOwners.remove(ownerUid);
      rethrow;
    } finally {
      release.complete();
    }
  }

  Future<T> _withRow<T>(
    String eventId,
    Future<T> Function(Transaction, Map<String, Object?>) action,
  ) => _db.transaction((tx) async {
    final rows = await tx.query(
      'synthetic_queue',
      where: 'client_event_id = ?',
      whereArgs: [eventId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Queue entry unavailable');
    return action(tx, rows.single);
  });

  @override
  Future<SyntheticQueueRecord?> prepareSubmission(String eventId, int now) =>
      _withRow(eventId, (tx, row) async {
        if ((row['status'] != 'queued' && row['status'] != 'retryScheduled') ||
            (row['next_attempt_at'] as int) > now) {
          return null;
        }
        final updated = Map<String, Object?>.from(row)
          ..addAll({
            'status': 'submitting',
            'attempts': (row['attempts'] as int) + 1,
          });
        await tx.update(
          'synthetic_queue',
          {'status': updated['status'], 'attempts': updated['attempts']},
          where: 'client_event_id = ?',
          whereArgs: [eventId],
        );
        return SyntheticQueueRecord.fromMap(updated);
      });

  @override
  Future<void> abortSubmission(String eventId) =>
      _withRow(eventId, (tx, row) async {
        if (row['status'] == 'submitting') {
          await tx.update(
            'synthetic_queue',
            {'status': 'queued'},
            where: 'client_event_id = ?',
            whereArgs: [eventId],
          );
        }
      });

  @override
  Future<void> requestResolution(String eventId) =>
      _withRow(eventId, (tx, row) async {
        if (row['status'] == 'resolved') {
          throw StateError('Queue entry unavailable');
        }
        await tx.update(
          'synthetic_queue',
          {'resolve_requested': 1, 'status': 'queued', 'attempts': 0},
          where: 'client_event_id = ?',
          whereArgs: [eventId],
        );
      });

  @override
  Future<void> retryNow(String eventId, int now) =>
      _withRow(eventId, (tx, row) async {
        if (row['status'] != 'retryNeeded' && row['status'] != 'blocked') {
          throw StateError('Queue entry is not awaiting manual retry');
        }
        if ((row['next_attempt_at'] as int) > now) {
          throw StateError('Server retry delay has not elapsed');
        }
        await tx.update(
          'synthetic_queue',
          {'status': 'queued', 'attempts': 0, 'next_attempt_at': 0},
          where: 'client_event_id = ?',
          whereArgs: [eventId],
        );
      });

  @override
  Future<void> recordFailure(String eventId, String status, int notBefore) =>
      _withRow(eventId, (tx, row) async {
        final current = row['next_attempt_at'] as int;
        final resolving = row['resolve_requested'] == 1;
        final nextStatus =
            resolving && row['status'] == 'queued' && status == 'retryNeeded'
            ? 'retryScheduled'
            : status;
        await tx.update(
          'synthetic_queue',
          {'status': nextStatus, 'next_attempt_at': max(current, notBefore)},
          where: 'client_event_id = ?',
          whereArgs: [eventId],
        );
      });

  @override
  Future<SyntheticQueueRecord> enqueue(
    SyntheticVerificationResult result, {
    SyntheticLocationFixture? location,
  }) async {
    if (result.outcome != VerificationOutcome.helpRequested &&
        result.outcome != VerificationOutcome.expired) {
      throw StateError('Verification outcome cannot create an incident');
    }
    return _enqueue(result.eventId, result.finishedAt, location: location);
  }

  @override
  Future<SyntheticQueueRecord> enqueueManual(DateTime activatedAt) =>
      _enqueue('manual:${newSyntheticUuid()}', activatedAt, manual: true);

  Future<SyntheticQueueRecord> _enqueue(
    String sourceId,
    DateTime activatedAt, {
    SyntheticLocationFixture? location,
    bool manual = false,
  }) {
    return _db.transaction((tx) async {
      final existing = await tx.query(
        'synthetic_queue',
        where: 'source_event_id = ?',
        whereArgs: [sourceId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return SyntheticQueueRecord.fromMap(existing.single);
      }
      // Different gestures and even a new process must reuse an open manual
      // incident. Check and insert in one owner-scoped SQLCipher transaction.
      if (manual) {
        final active = await tx.query(
          'synthetic_queue',
          where: "source_event_id GLOB 'manual:*' AND status <> 'resolved'",
          limit: 1,
        );
        if (active.isNotEmpty) {
          return SyntheticQueueRecord.fromMap(active.single);
        }
      }
      final count =
          Sqflite.firstIntValue(
            await tx.rawQuery('SELECT COUNT(*) FROM synthetic_queue'),
          ) ??
          0;
      if (count >= 50) throw StateError('Synthetic queue is full');
      final row = <String, Object?>{
        'source_event_id': sourceId,
        'client_event_id': newSyntheticUuid(),
        'idempotency_key': newSyntheticUuid(),
        'activated_at': DateTime.fromMillisecondsSinceEpoch(
          activatedAt.millisecondsSinceEpoch,
          isUtc: true,
        ).toIso8601String(),
        'status': 'queued',
        'attempts': 0,
        'next_attempt_at': 0,
        'resolve_requested': 0,
        'server_id': null,
        'location_json': location == null ? null : jsonEncode(location.toMap()),
      };
      await tx.insert('synthetic_queue', row);
      return SyntheticQueueRecord.fromMap(row);
    });
  }

  @override
  Future<List<SyntheticQueueRecord>> list() async => (await _db.query(
    'synthetic_queue',
    orderBy: 'rowid ASC',
  )).map(SyntheticQueueRecord.fromMap).toList();
  @override
  Future<void> update(String eventId, Map<String, Object?> changes) async {
    const allowed = {
      'status',
      'attempts',
      'next_attempt_at',
      'resolve_requested',
      'server_id',
    };
    if (changes.isEmpty || changes.keys.any((key) => !allowed.contains(key))) {
      throw StateError('Invalid queue update');
    }
    await _db.transaction((tx) async {
      if (await tx.update(
            'synthetic_queue',
            changes,
            where: 'client_event_id = ?',
            whereArgs: [eventId],
          ) !=
          1) {
        throw StateError('Queue entry unavailable');
      }
    });
  }

  @override
  Future<void> completeSubmission(
    String eventId,
    String serverId,
    bool resolved,
  ) async {
    await _db.transaction((tx) async {
      final rows = await tx.query(
        'synthetic_queue',
        where: 'client_event_id = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Queue entry unavailable');
      final resolutionRequested = rows.single['resolve_requested'] == 1;
      final status = resolved
          ? 'resolved'
          : resolutionRequested
          ? 'queued'
          : 'serverAccepted';
      if (await tx.update(
            'synthetic_queue',
            {'status': status, 'server_id': serverId},
            where: 'client_event_id = ?',
            whereArgs: [eventId],
          ) !=
          1) {
        throw StateError('Queue entry unavailable');
      }
    });
  }

  @override
  Future<void> close() async {
    try {
      await _db.close();
    } finally {
      _openOwners.remove(_ownerUid);
    }
  }
}
