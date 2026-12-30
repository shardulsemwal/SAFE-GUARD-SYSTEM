import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../verification/verification_controller.dart';
import 'synthetic_journal.dart';

class SyntheticSession {
  SyntheticSession._(this.uid, this.token);
  final String uid, token;

  // This checks that a token is an emulator fixture, not its authenticity.
  // The emulator-backed server remains responsible for token verification.
  static SyntheticSession fromEmulatorToken(String token) {
    if (!kDebugMode) throw StateError('Synthetic mode unavailable');
    try {
      final parts = token.split('.');
      if (parts.length != 3 || parts[2].isNotEmpty) {
        throw const FormatException();
      }
      final header = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[0]))),
      ) as Map<String, dynamic>;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      final uid = payload['sub'];
      if (header['alg'] != 'none' ||
          payload['aud'] != 'demo-safeguard-phase9' ||
          payload['iss'] !=
              'https://securetoken.google.com/demo-safeguard-phase9' ||
          payload['email_verified'] != true ||
          uid is! String ||
          uid.isEmpty ||
          uid.length > 128) {
        throw const FormatException();
      }
      return SyntheticSession._(uid, token);
    } catch (_) {
      throw StateError('An Auth emulator session is required');
    }
  }
}

class SyntheticResponse {
  const SyntheticResponse(this.serverId, this.status);
  final String serverId, status;
}

abstract interface class SyntheticTransport {
  Future<SyntheticResponse> submit(
    SyntheticQueueRecord record,
    SyntheticSession session,
    CancelToken cancel,
  );
}

class SyntheticTransportFailure implements Exception {
  const SyntheticTransportFailure({
    this.retryable = false,
    this.retryAfter,
    this.unauthenticated = false,
  });
  final bool retryable;
  final Duration? retryAfter;
  final bool unauthenticated;
}

class PrivateSyntheticTransport implements SyntheticTransport {
  PrivateSyntheticTransport(Uri endpoint, {Dio? dio})
    : _base = _validateEndpoint(endpoint),
      _dio =
          dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 10)));
  final Uri _base;
  final Dio _dio;

  static Duration? _retryAfter(Headers headers) {
    final value = headers.value('retry-after') ?? '';
    final seconds = int.tryParse(value);
    if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
    if (value.isNotEmpty) {
      try {
        final remaining = HttpDate.parse(value)
            .difference(DateTime.now().toUtc());
        return remaining.isNegative ? Duration.zero : remaining;
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static Uri _validateEndpoint(Uri value) {
    if (!kDebugMode ||
        value.scheme != 'https' ||
        value.userInfo.isNotEmpty ||
        value.hasQuery ||
        value.hasFragment ||
        (value.path.isNotEmpty && value.path != '/')) {
      throw StateError('Synthetic HTTPS endpoint required');
    }
    final address = InternetAddress.tryParse(value.host);
    if (address == null || address.type != InternetAddressType.IPv4) {
      throw StateError('Private IPv4 endpoint required');
    }
    final b = address.rawAddress;
    final private =
        b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 127 && b[1] == 0 && b[2] == 0 && b[3] == 1);
    if (!private) throw StateError('Private IPv4 endpoint required');
    return value;
  }

  @override
  Future<SyntheticResponse> submit(
    SyntheticQueueRecord record,
    SyntheticSession session,
    CancelToken cancel,
  ) async {
    final location = record.location;
    if (location != null &&
        (location.length != 6 ||
            location['latitude'] != 1 ||
            location['longitude'] != 2 ||
            location['accuracyMeters'] != 25 ||
            (location['source'] != 'current' &&
                location['source'] != 'lastKnown') ||
            (location['precision'] != 'precise' &&
                location['precision'] != 'approximate') ||
            location['capturedAt'] is! String ||
            DateTime.tryParse(location['capturedAt'] as String) == null)) {
      throw const SyntheticTransportFailure();
    }
    // Freeze the only permitted fixture before the first asynchronous call.
    final safeLocation = location == null
        ? null
        : <String, Object>{
            'latitude': 1,
            'longitude': 2,
            'accuracyMeters': 25,
            'capturedAt': location['capturedAt'] as String,
            'source': location['source'] as String,
            'precision': location['precision'] as String,
          };
    final options = Options(
      followRedirects: false,
      validateStatus: (_) => true,
      receiveTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 10),
    );
    try {
      // Never send an emulator token until the endpoint identifies as the
      // separately guarded synthetic-only server. HTTPS validation stays enabled.
      final health = await _dio.getUri<Map<String, dynamic>>(
        _base.resolve('/health'),
        options: options,
        cancelToken: cancel,
      );
      final healthCode = health.statusCode ?? 0;
      if (healthCode == 429 || healthCode >= 500) {
        throw SyntheticTransportFailure(
          retryable: true,
          retryAfter: _retryAfter(health.headers),
        );
      }
      if (health.statusCode != 200 ||
          health.data?['service'] != 'safeguard-synthetic-api') {
        throw const SyntheticTransportFailure();
      }
      final creation = <String, Object?>{
        'clientEventId': record.clientEventId,
        'detectionType': 'test',
        'activatedAt': record.activatedAt,
        'location': safeLocation,
      };
      final response = await _dio.postUri<Map<String, dynamic>>(
        _base.resolve(
          record.resolveRequested
              ? '/api/v1/alerts/reconcile'
              : '/api/v1/alerts',
        ),
        data: record.resolveRequested
            ? {'creation': creation, 'resolve': true}
            : creation,
        options: options.copyWith(
          headers: {
            'Authorization': 'Bearer ${session.token}',
            'Idempotency-Key': record.idempotencyKey,
          },
        ),
        cancelToken: cancel,
      );
      final code = response.statusCode ?? 0;
      if (code == 401) {
        throw const SyntheticTransportFailure(unauthenticated: true);
      }
      if (code == 429 || code >= 500) {
        throw SyntheticTransportFailure(
          retryable: true,
          retryAfter: _retryAfter(response.headers),
        );
      }
      if (code != 202) throw const SyntheticTransportFailure();
      final alert = response.data?['alert'];
      if (alert is! Map ||
          alert['id'] is! String ||
          (alert['status'] != 'active' && alert['status'] != 'resolved') ||
          alert['detectionType'] != 'test') {
        throw const SyntheticTransportFailure();
      }
      return SyntheticResponse(
        alert['id'] as String,
        alert['status'] as String,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (error.type == DioExceptionType.badCertificate) {
        throw const SyntheticTransportFailure();
      }
      throw const SyntheticTransportFailure(retryable: true);
    }
  }
}

class SyntheticQueueEngine {
  SyntheticQueueEngine({
    required this.ownerUid,
    required this.journal,
    required this.transport,
    required this.session,
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random.secure() {
    if (!kDebugMode) throw StateError('Synthetic mode unavailable');
  }
  final String ownerUid;
  final SyntheticJournal journal;
  final SyntheticTransport transport;
  final Future<SyntheticSession?> Function({bool forceRefresh}) session;
  final DateTime Function() _now;
  final Random _random;
  bool _running = false, _foreground = true;
  bool _driverEnabled = false, _driverRunning = false;
  bool _driveRequested = false;
  int _generation = 0;
  String? failureStatus;
  CancelToken? _cancel;
  String? _inFlightEventId;
  Timer? _timer;

  Future<List<SyntheticQueueRecord>> visibleEntries() async {
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    final entries = await journal.list();
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    return entries;
  }

  Completer<void>? _runFinished;

  Future<SyntheticQueueRecord> accept(
    VerificationResult result, {
    SyntheticLocationFixture? location,
  }) async {
    if (result is! SyntheticVerificationResult) {
      throw StateError('Only synthetic verification is supported');
    }
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    final record = await journal.enqueue(result, location: location);
    if (_driverEnabled) unawaited(_drive());
    return record;
  }

  // No sensor result is fabricated. The wire contract remains test-only.
  Future<SyntheticQueueRecord> activateManualTest() async {
    final activatedAt = _now().toUtc();
    final generation = _generation;
    if (!_foreground ||
        (await session())?.uid != ownerUid ||
        generation != _generation) {
      throw StateError('Synthetic session unavailable');
    }
    final record = await journal.enqueueManual(activatedAt);
    if (_foreground && _driverEnabled) unawaited(_drive());
    return record;
  }

  Future<void> recover() async {
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    for (final item in await journal.list()) {
      if (item.status == 'submitting') {
        await journal.update(item.clientEventId, {'status': 'queued'});
      }
    }
  }

  void interrupt() {
    _foreground = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    _cancel?.cancel();
  }

  // Retain foreground journal access while explicitly preventing delivery.
  Future<void> pauseForOffline() async {
    _driverEnabled = false;
    interrupt();
    _foreground = true;
    final generation = _generation;
    final previous = _runFinished;
    if (previous != null) await previous.future;
    if (!_foreground || generation != _generation) return;
    await recover();
  }

  Future<void> resume() async {
    _foreground = true;
    _driverEnabled = true;
    failureStatus = null;
    final generation = _generation;
    final previous = _runFinished;
    if (previous != null) await previous.future;
    if (!_foreground || generation != _generation) return;
    await recover();
    await _drive();
  }

  Future<void> _drive() async {
    if (!_foreground || !_driverEnabled) return;
    if (_driverRunning) {
      _driveRequested = true;
      return;
    }
    _driverRunning = true;
    _driveRequested = false;
    final generation = _generation;
    try {
      _timer?.cancel();
      _timer = null;
      await runOnce();
      if (!_foreground ||
          generation != _generation ||
          (await session())?.uid != ownerUid) {
        return;
      }
      final entries = (await journal.list())
          .where(
            (item) =>
                item.status == 'queued' || item.status == 'retryScheduled',
          )
          .toList();
      if (entries.isEmpty || !_foreground || generation != _generation) return;
      entries.sort((a, b) => a.nextAttemptAt.compareTo(b.nextAttemptAt));
      final milliseconds = max(
        0,
        entries.first.nextAttemptAt - _now().millisecondsSinceEpoch,
      );
      _timer = Timer(
        Duration(milliseconds: milliseconds),
        () => unawaited(_drive()),
      );
    } catch (_) {
      // Storage failures must be surfaced, never treated as an accepted SOS.
      failureStatus = 'storageUnavailable';
    } finally {
      _driverRunning = false;
      if (_foreground && _driverEnabled && generation != _generation) {
        unawaited(_restartAfterInterrupt());
      } else if (_foreground && _driverEnabled && _driveRequested) {
        unawaited(_drive());
      }
    }
  }

  Future<void> _restartAfterInterrupt() async {
    try {
      if (!_foreground) return;
      await recover();
      await _drive();
    } catch (_) {
      failureStatus = 'storageUnavailable';
    }
  }

  Future<void> requestResolution(String eventId) async {
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    if (_inFlightEventId == eventId) _cancel?.cancel();
    await journal.requestResolution(eventId);
    if (_driverEnabled) unawaited(_drive());
  }

  Future<void> retryNow(String eventId) async {
    if (!_foreground || (await session())?.uid != ownerUid) {
      throw StateError('Synthetic session unavailable');
    }
    await journal.retryNow(eventId, _now().millisecondsSinceEpoch);
    if (_driverEnabled) unawaited(_drive());
  }

  Future<void> runOnce() async {
    if (_running || !_foreground) return;
    _running = true;
    final generation = _generation;
    final done = Completer<void>();
    _runFinished = done;
    try {
      final identity = await session();
      if (!_foreground ||
          generation != _generation ||
          identity == null ||
          identity.uid != ownerUid) {
        return;
      }
      final entries = await journal.list();
      final due = entries
          .where(
            (item) =>
                (item.status == 'queued' || item.status == 'retryScheduled') &&
                item.nextAttemptAt <= _now().millisecondsSinceEpoch,
          )
          .toList();
      if (due.isEmpty) return;
      final cancel = CancelToken();
      _cancel = cancel;
      _inFlightEventId = due.first.clientEventId;
      // Atomically re-read the resolution flag and persist in-flight state.
      final record = await journal.prepareSubmission(
        due.first.clientEventId,
        _now().millisecondsSinceEpoch,
      );
      if (record == null) return;
      if (cancel.isCancelled) {
        await journal.abortSubmission(record.clientEventId);
        return;
      }
      final attempt = record.attempts;
      if (!_foreground ||
          generation != _generation ||
          (await session())?.uid != ownerUid ||
          generation != _generation ||
          cancel.isCancelled) {
        if (cancel.isCancelled) {
          await journal.abortSubmission(record.clientEventId);
        }
        return;
      }
      try {
        SyntheticResponse response;
        try {
          response = await transport.submit(record, identity, cancel);
        } on SyntheticTransportFailure catch (failure) {
          if (!failure.unauthenticated) rethrow;
          final refreshed = await session(forceRefresh: true);
          if (!_foreground ||
              generation != _generation ||
              refreshed == null ||
              refreshed.uid != ownerUid) {
            throw const SyntheticTransportFailure();
          }
          response = await transport.submit(record, refreshed, cancel);
        }
        if (!_foreground ||
            generation != _generation ||
            (await session())?.uid != ownerUid ||
            generation != _generation) {
          return;
        }
        await journal.completeSubmission(
          record.clientEventId,
          response.serverId,
          response.status == 'resolved',
        );
      } on SyntheticTransportFailure catch (failure) {
        if (!_foreground ||
            generation != _generation ||
            (await session())?.uid != ownerUid ||
            generation != _generation) {
          return;
        }
        if (!failure.retryable) {
          await journal.recordFailure(record.clientEventId, 'blocked', 0);
        } else if (attempt >= 9) {
          final delay = failure.retryAfter ?? Duration.zero;
          await journal.recordFailure(
            record.clientEventId,
            'retryNeeded',
            _now().add(delay).millisecondsSinceEpoch,
          );
        } else {
          final cappedSeconds = min(60, 1 << min(attempt - 1, 6));
          final jitter = Duration(
            milliseconds: _random.nextInt(cappedSeconds * 1000 + 1),
          );
          final serverDelay = failure.retryAfter ?? Duration.zero;
          final delay = serverDelay > jitter ? serverDelay : jitter;
          await journal.recordFailure(
            record.clientEventId,
            'retryScheduled',
            _now().add(delay).millisecondsSinceEpoch,
          );
        }
      } on DioException catch (error) {
        if (!CancelToken.isCancel(error)) rethrow;
      } finally {
        if (identical(_cancel, cancel)) {
          _cancel = null;
          _inFlightEventId = null;
        }
      }
    } finally {
      _cancel = null;
      _inFlightEventId = null;
      _running = false;
      _runFinished = null;
      done.complete();
    }
  }
}

// Default-off; only a separately approved debug/emulator harness may override.
final syntheticQueueEngineProvider = Provider<SyntheticQueueEngine?>(
  (ref) => null,
);
