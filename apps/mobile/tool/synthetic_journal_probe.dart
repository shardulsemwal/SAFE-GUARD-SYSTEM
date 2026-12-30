// Local simulator-only storage probe. Never connects to Firebase or a backend.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:safeguard/features/sos/synthetic_journal.dart';
import 'package:safeguard/features/verification/verification_controller.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('SAFEGUARD_SYNTHETIC_STORAGE_PROBE');
  const phase = String.fromEnvironment('SAFEGUARD_STORAGE_PROBE_PHASE');
  if (!kDebugMode || !enabled || (phase != 'write' && phase != 'recover')) {
    debugPrint('SYNTHETIC_STORAGE_PROBE_DISABLED');
    return;
  }
  var stage = 'open';
  try {
    final journal = await SqlCipherSyntheticJournal.open('synthetic-owner-a');
    final result = SyntheticVerificationResult(
      eventId: 'synthetic-storage-canary-marker',
      outcome: VerificationOutcome.expired,
      finishedAt: DateTime.utc(2026),
    );
    if (phase == 'write') {
      await journal.enqueue(result);
      debugPrint('SYNTHETIC_STORAGE_WRITE_COMMITTED');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Simulate abrupt process termination without closing the database.
      exit(0);
    }
    stage = 'recovery';
    final recovered = await journal.list();
    final original = recovered
        .where((row) => row.sourceEventId == result.eventId)
        .toList();
    if (original.length != 1 || original.single.status != 'queued') {
      throw StateError('recovery');
    }
    stage = 'dedupe';
    final duplicate = await journal.enqueue(result);
    if (duplicate.clientEventId != original.single.clientEventId ||
        duplicate.idempotencyKey != original.single.idempotencyKey) {
      throw StateError('dedupe');
    }
    stage = 'rollback';
    var rejected = false;
    try {
      await journal.update(duplicate.clientEventId, {'status': null});
    } catch (_) {
      rejected = true;
    }
    if (!rejected ||
        (await journal.list())
                .firstWhere((row) => row.sourceEventId == result.eventId)
                .status !=
            'queued') {
      throw StateError('rollback');
    }
    stage = 'migration';
    await journal.enqueue(
      SyntheticVerificationResult(
        eventId: 'synthetic-storage-second',
        outcome: VerificationOutcome.expired,
        finishedAt: DateTime.utc(2026),
      ),
    );
    if ((await journal.list()).length != 2) throw StateError('migration');
    stage = 'transactional-race';
    await journal.update(duplicate.clientEventId, {
      'status': 'retryNeeded',
      'next_attempt_at': 1200,
    });
    var earlyRetryRejected = false;
    try {
      await journal.retryNow(duplicate.clientEventId, 1199);
    } on StateError {
      earlyRetryRejected = true;
    }
    if (!earlyRetryRejected) throw StateError('early retry accepted');
    await journal.retryNow(duplicate.clientEventId, 1200);
    final prepared = await journal.prepareSubmission(
      duplicate.clientEventId,
      1200,
    );
    if (prepared == null) throw StateError('prepare');
    await journal.requestResolution(duplicate.clientEventId);
    await journal.completeSubmission(
      duplicate.clientEventId,
      'synthetic',
      false,
    );
    final reconciled = (await journal.list()).firstWhere(
      (row) => row.clientEventId == duplicate.clientEventId,
    );
    if (!reconciled.resolveRequested || reconciled.status != 'queued') {
      throw StateError('resolution lost');
    }
    stage = 'owner';
    await journal.close();
    final other = await SqlCipherSyntheticJournal.open('synthetic-owner-b');
    if ((await other.list()).isNotEmpty) throw StateError('owner isolation');
    await other.close();
    stage = 'files';
    final root = await getDatabasesPath();
    final files = await Directory('$root/safeguard_synthetic')
        .list()
        .where((e) => e.path.endsWith('.db'))
        .toList();
    if (files.length != 2) throw StateError('files');
    for (final entry in files) {
      stage = 'plaintext';
      final bytes = await File(entry.path).readAsBytes();
      if (String.fromCharCodes(bytes)
          .contains('synthetic-storage-canary-marker')) {
        throw StateError('plaintext');
      }
      stage = 'wrong-key';
      var wrongKeyRejected = false;
      try {
        final db = await openDatabase(
          entry.path,
          password: 'not-the-real-key',
          singleInstance: false,
        );
        try {
          await db.rawQuery('SELECT * FROM synthetic_queue');
        } finally {
          await db.close();
        }
      } catch (_) {
        wrongKeyRejected = true;
      }
      if (!wrongKeyRejected) throw StateError('wrong key');
    }
    if (Platform.isIOS || Platform.isAndroid) {
      stage = 'missing-key';
      const storage = FlutterSecureStorage(
        aOptions: AndroidOptions(
          storageNamespace: 'safeguard_synthetic_queue',
          resetOnError: false,
          migrateOnAlgorithmChange: false,
        ),
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.unlocked_this_device,
          synchronizable: false,
        ),
      );
      const name = 'synthetic_queue_key_index';
      final saved = await storage.read(key: name);
      if (saved == null) throw StateError('missing fixture');
      try {
        await storage.delete(key: name);
        var refused = false;
        try {
          final unexpected = await SqlCipherSyntheticJournal.open(
            'synthetic-owner-a',
          );
          await unexpected.close();
        } on StateError {
          refused = true;
        }
        if (!refused) throw StateError('missing key accepted');
      } finally {
        await storage.write(key: name, value: saved);
        if (Platform.isAndroid) {
          await const MethodChannel('safeguard/synthetic_queue')
              .invokeMethod<void>('flushKeyStore');
        }
      }
      final restored = await SqlCipherSyntheticJournal.open(
        'synthetic-owner-a',
      );
      if ((await restored.list()).length != 2) throw StateError('restore');
      await restored.close();
    }
    debugPrint('SYNTHETIC_STORAGE_RECOVERY_OK');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(0);
  } catch (error) {
    debugPrint('SYNTHETIC_STORAGE_PROBE_FAILED:$stage');
    const safeMessages = {
      'Existing encrypted queue key unavailable',
      'Secure key index unavailable',
      'Secure key unavailable',
      'Invalid secure key index',
      'Encrypted queue file unavailable',
      'Invalid secure key',
      'Encrypted database unavailable',
    };
    if (error is StateError && safeMessages.contains(error.message)) {
      debugPrint('SYNTHETIC_STORAGE_REASON:${error.message}');
    } else {
      debugPrint('SYNTHETIC_STORAGE_ERROR_TYPE:${error.runtimeType}');
      final message = error.toString().toLowerCase();
      for (final category in [
        'duplicate column name',
        'file is not a database',
        'database is locked',
        'disk i/o error',
        'no such table',
        'open_failed',
        'queries can be performed',
        'cannot execute',
        'not supported',
        'unknown pragma',
        'syntax error',
        'readonly',
        'read-only',
      ]) {
        if (message.contains(category)) {
          debugPrint('SYNTHETIC_STORAGE_SQL_CATEGORY:$category');
        }
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(1);
  }
}
