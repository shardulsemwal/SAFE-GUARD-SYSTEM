import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/sos/synthetic_journal.dart';
import 'package:safeguard/features/sos/synthetic_queue_engine.dart';
import 'package:safeguard/features/sos/synthetic_queue_widgets.dart';
import 'package:safeguard/features/verification/verification_controller.dart';

import '../tool/phase9_device.dart' as device_harness;

SyntheticSession session(String uid) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return SyntheticSession.fromEmulatorToken(
    '${part({'alg': 'none'})}.${part({'sub': uid, 'aud': 'demo-safeguard-phase9', 'iss': 'https://securetoken.google.com/demo-safeguard-phase9', 'email_verified': true})}.',
  );
}

class MemoryJournal implements SyntheticJournal {
  final Map<String, Map<String, Object?>> rows = {};
  @override
  Future<SyntheticQueueRecord> enqueue(
    SyntheticVerificationResult result, {
    SyntheticLocationFixture? location,
  }) async {
    if (result.outcome != VerificationOutcome.expired &&
        result.outcome != VerificationOutcome.helpRequested) {
      throw StateError('invalid');
    }
    for (final row in rows.values) {
      if (row['source_event_id'] == result.eventId) {
        return SyntheticQueueRecord.fromMap(row);
      }
    }
    final id = newSyntheticUuid();
    final row = <String, Object?>{
      'source_event_id': result.eventId,
      'client_event_id': id,
      'idempotency_key': newSyntheticUuid(),
      'activated_at': '2026-01-01T00:00:00.000Z',
      'status': 'queued',
      'attempts': 0,
      'next_attempt_at': 0,
      'resolve_requested': 0,
      'server_id': null,
      'location_json': location == null ? null : jsonEncode(location.toMap()),
    };
    rows[id] = row;
    return SyntheticQueueRecord.fromMap(row);
  }

  @override
  Future<List<SyntheticQueueRecord>> list() async =>
      rows.values.map(SyntheticQueueRecord.fromMap).toList();
  @override
  Future<void> update(String eventId, Map<String, Object?> changes) async {
    final row = rows[eventId];
    if (row == null) throw StateError('missing');
    row.addAll(changes);
  }

  @override
  Future<SyntheticQueueRecord?> prepareSubmission(
    String eventId,
    int now,
  ) async {
    final row = rows[eventId];
    if (row == null) throw StateError('missing');
    if ((row['status'] != 'queued' && row['status'] != 'retryScheduled') ||
        (row['next_attempt_at'] as int) > now) {
      return null;
    }
    row['status'] = 'submitting';
    row['attempts'] = (row['attempts'] as int) + 1;
    return SyntheticQueueRecord.fromMap(row);
  }

  @override
  Future<void> abortSubmission(String eventId) async {
    final row = rows[eventId];
    if (row == null) throw StateError('missing');
    if (row['status'] == 'submitting') row['status'] = 'queued';
  }

  @override
  Future<void> requestResolution(String eventId) async {
    final row = rows[eventId];
    if (row == null || row['status'] == 'resolved') throw StateError('missing');
    row.addAll({'resolve_requested': 1, 'status': 'queued', 'attempts': 0});
  }

  @override
  Future<void> retryNow(String eventId, int now) async {
    final row = rows[eventId];
    if (row == null ||
        (row['status'] != 'retryNeeded' && row['status'] != 'blocked')) {
      throw StateError('not retryable');
    }
    if ((row['next_attempt_at'] as int) > now) throw StateError('retry delay');
    row.addAll({'status': 'queued', 'attempts': 0, 'next_attempt_at': 0});
  }

  @override
  Future<void> recordFailure(
    String eventId,
    String status,
    int notBefore,
  ) async {
    final row = rows[eventId];
    if (row == null) throw StateError('missing');
    row['status'] =
        row['resolve_requested'] == 1 &&
            row['status'] == 'queued' &&
            status == 'retryNeeded'
        ? 'retryScheduled'
        : status;
    row['next_attempt_at'] = max(row['next_attempt_at'] as int, notBefore);
  }

  @override
  Future<void> completeSubmission(
    String eventId,
    String serverId,
    bool resolved,
  ) async {
    final row = rows[eventId];
    if (row == null) throw StateError('missing');
    row['status'] = resolved
        ? 'resolved'
        : row['resolve_requested'] == 1
        ? 'queued'
        : 'serverAccepted';
    row['server_id'] = serverId;
  }

  @override
  Future<void> close() async {}
}

class FakeTransport implements SyntheticTransport {
  FakeTransport(this.handler);
  final Future<SyntheticResponse> Function(
    SyntheticQueueRecord record,
    SyntheticSession session,
  )
  handler;
  @override
  Future<SyntheticResponse> submit(
    SyntheticQueueRecord record,
    SyntheticSession identity,
    CancelToken cancel,
  ) => handler(record, identity);
}

class DelayedPrepareJournal extends MemoryJournal {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<SyntheticQueueRecord?> prepareSubmission(String id, int now) async {
    entered.complete();
    await release.future;
    return super.prepareSubmission(id, now);
  }
}

class FixtureHttpAdapter implements HttpClientAdapter {
  final entered = Completer<void>();
  final release = Completer<void>();
  Map<String, dynamic>? sentBody;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/health')) {
      entered.complete();
      await release.future;
      return ResponseBody.fromString(
        '{"service":"safeguard-synthetic-api"}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    sentBody = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    return ResponseBody.fromString(
      '{"alert":{"id":"synthetic","status":"active","detectionType":"test"}}',
      202,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class UnavailableHealthAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '{"error":"unavailable"}',
    503,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'retry-after': ['120'],
    },
  );
  @override
  void close({bool force = false}) {}
}

SyntheticVerificationResult result(
  String id, [
  VerificationOutcome outcome = VerificationOutcome.expired,
]) => SyntheticVerificationResult(
  eventId: id,
  outcome: outcome,
  finishedAt: DateTime.utc(2026),
);

void main() {
  testWidgets(
    'a saved test incident needs an explicit action before another can be created',
    (tester) async {
      final gate = device_harness.SyntheticCreationGate();
      final journal = MemoryJournal();
      var entries = <SyntheticQueueRecord>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) =>
                  device_harness.SyntheticCreationControls(
                    gate: gate,
                    hasEntries: entries.isNotEmpty,
                    busy: false,
                    online: false,
                    onCreate: () async {
                      final id = gate.eventId(hasEntries: entries.isNotEmpty);
                      await journal.enqueue(result(id));
                      gate.saved();
                      entries = await journal.list();
                      setState(() {});
                    },
                    onPrepareAnother: () => setState(gate.prepareAnother),
                    onRepeat: () async {
                      await journal.enqueue(
                        result(entries.first.sourceEventId),
                      );
                      entries = await journal.list();
                      setState(() {});
                    },
                  ),
            ),
          ),
        ),
      );
      final create = find.widgetWithText(
        FilledButton,
        'Queue synthetic incident',
      );
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(entries.length, 1);
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      await tester.tap(find.text('Repeat first test event'));
      await tester.pumpAndSettle();
      expect(entries.length, 1);
      await tester.tap(find.text('Prepare another separate test incident'));
      await tester.pumpAndSettle();
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(entries.length, 2);
    },
  );

  test(
    'one create action retains its event ID and requires explicit rearming',
    () async {
      final gate = device_harness.SyntheticCreationGate();
      final journal = MemoryJournal();
      final firstId = gate.eventId(hasEntries: false);
      final first = await journal.enqueue(result(firstId));
      // A stale/failed UI refresh must retry the same event and key.
      final retryId = gate.eventId(hasEntries: false);
      final replay = await journal.enqueue(result(retryId));
      expect(retryId, firstId);
      expect(replay.clientEventId, first.clientEventId);
      expect(replay.idempotencyKey, first.idempotencyKey);
      expect((await journal.list()).length, 1);
      gate.saved();
      expect(gate.canCreate(hasEntries: true), isFalse);
      expect(() => gate.eventId(hasEntries: true), throwsStateError);
      // A fresh process with restored entries also starts locked.
      expect(
        device_harness.SyntheticCreationGate().canCreate(hasEntries: true),
        isFalse,
      );
      gate.prepareAnother();
      final secondId = gate.eventId(hasEntries: true);
      expect(secondId, isNot(firstId));
      await journal.enqueue(result(secondId));
      expect((await journal.list()).length, 2);
    },
  );

  test('temporary health failures preserve server retry delays', () async {
    final dio = Dio()..httpClientAdapter = UnavailableHealthAdapter();
    final transport = PrivateSyntheticTransport(
      Uri.parse('https://127.0.0.1:8443'),
      dio: dio,
    );
    final record = await MemoryJournal().enqueue(result('health-failure'));
    await expectLater(
      transport.submit(record, session('alice'), CancelToken()),
      throwsA(
        isA<SyntheticTransportFailure>()
            .having((failure) => failure.retryable, 'retryable', true)
            .having(
              (failure) => failure.retryAfter,
              'retryAfter',
              const Duration(seconds: 120),
            ),
      ),
    );
  });

  test('accepts only unsigned demo-emulator identities and private HTTPS endpoints', () {
    expect(session('alice').uid, 'alice');
    expect(
      () => SyntheticSession.fromEmulatorToken('not-a-token'),
      throwsStateError,
    );
    expect(
      () => PrivateSyntheticTransport(Uri.parse('https://example.com')),
      throwsStateError,
    );
    expect(
      () => PrivateSyntheticTransport(Uri.parse('http://127.0.0.1:3001')),
      throwsStateError,
    );
    expect(
      () => PrivateSyntheticTransport(Uri.parse('https://127.0.0.1:8443')),
      returnsNormally,
    );
  });

  test('rejects non-fixture coordinates before any network request', () async {
    final transport = PrivateSyntheticTransport(
      Uri.parse('https://127.0.0.1:8443'),
    );
    final record = SyntheticQueueRecord(
      sourceEventId: 'synthetic',
      clientEventId: newSyntheticUuid(),
      idempotencyKey: newSyntheticUuid(),
      activatedAt: DateTime.utc(2026).toIso8601String(),
      status: 'queued',
      attempts: 0,
      nextAttemptAt: 0,
      resolveRequested: false,
      location: {
        'latitude': 3,
        'longitude': 2,
        'accuracyMeters': 25,
        'capturedAt': DateTime.utc(2026).toIso8601String(),
        'source': 'current',
        'precision': 'precise',
      },
    );
    await expectLater(
      transport.submit(record, session('alice'), CancelToken()),
      throwsA(isA<SyntheticTransportFailure>()),
    );
  });

  test(
    'freezes the synthetic location before the asynchronous health check',
    () async {
      final adapter = FixtureHttpAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final transport = PrivateSyntheticTransport(
        Uri.parse('https://127.0.0.1:8443'),
        dio: dio,
      );
      final location = <String, dynamic>{
        'latitude': 1,
        'longitude': 2,
        'accuracyMeters': 25,
        'capturedAt': DateTime.utc(2026).toIso8601String(),
        'source': 'current',
        'precision': 'precise',
      };
      final record = SyntheticQueueRecord(
        sourceEventId: 'synthetic',
        clientEventId: newSyntheticUuid(),
        idempotencyKey: newSyntheticUuid(),
        activatedAt: DateTime.utc(2026).toIso8601String(),
        status: 'queued',
        attempts: 0,
        nextAttemptAt: 0,
        resolveRequested: false,
        location: location,
      );
      final pending = transport.submit(record, session('alice'), CancelToken());
      await adapter.entered.future;
      location['latitude'] = 3;
      adapter.release.complete();
      await pending;
      expect(
        (adapter.sentBody!['location'] as Map<String, dynamic>)['latitude'],
        1,
      );
    },
  );

  test('retains only a fixed synthetic location fixture', () async {
    final journal = MemoryJournal();
    final engine = SyntheticQueueEngine(
      ownerUid: 'alice',
      journal: journal,
      session: ({forceRefresh = false}) async => session('alice'),
      transport: FakeTransport(
        (_, _) async => const SyntheticResponse('server', 'active'),
      ),
    );
    final fixture = SyntheticLocationFixture(
      capturedAt: DateTime.utc(2026),
      source: 'lastKnown',
      precision: 'approximate',
    );
    final record = await engine.accept(result('fixture'), location: fixture);
    expect(record.location, fixture.toMap());
  });

  test(
    'persists synthetic intent once, rejects live and cancelled results',
    () async {
      final journal = MemoryJournal();
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport(
          (_, _) async => const SyntheticResponse('server', 'active'),
        ),
      );
      final first = await engine.accept(result('source'));
      final duplicate = await engine.accept(result('source'));
      expect(first.clientEventId, duplicate.clientEventId);
      expect(first.idempotencyKey, duplicate.idempotencyKey);
      await expectLater(
        engine.accept(result('safe', VerificationOutcome.safe)),
        throwsStateError,
      );
      await expectLater(
        engine.accept(
          LiveVerificationResult(
            eventId: 'live',
            outcome: VerificationOutcome.expired,
            finishedAt: DateTime.utc(2026),
          ),
        ),
        throwsStateError,
      );
      expect((await journal.list()).length, 1);
    },
  );

  test(
    'lost response retries the same persisted id and key; recovery keeps both',
    () async {
      var now = DateTime.utc(2026);
      final journal = MemoryJournal();
      final sent = <SyntheticQueueRecord>[];
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        now: () => now,
        random: Random(0),
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport((record, _) async {
          expect(journal.rows[record.clientEventId]!['status'], 'submitting');
          sent.add(record);
          if (sent.length == 1) {
            throw const SyntheticTransportFailure(retryable: true);
          }
          return const SyntheticResponse('synthetic-server-id', 'active');
        }),
      );
      final created = await engine.accept(result('event'));
      await engine.runOnce();
      expect((await journal.list()).single.status, 'retryScheduled');
      now = now.add(const Duration(minutes: 2));
      await engine.runOnce();
      expect((await journal.list()).single.status, 'serverAccepted');
      expect(sent.map((e) => e.idempotencyKey).toSet(), {
        created.idempotencyKey,
      });
      await journal.update(created.clientEventId, {'status': 'submitting'});
      await engine.recover();
      final recovered = (await journal.list()).single;
      expect(recovered.status, 'queued');
      expect(recovered.idempotencyKey, created.idempotencyKey);
    },
  );

  test('eight retries then Retry Needed, without deleting the entry', () async {
    var now = DateTime.utc(2026);
    final journal = MemoryJournal();
    final engine = SyntheticQueueEngine(
      ownerUid: 'alice',
      journal: journal,
      now: () => now,
      random: Random(1),
      session: ({forceRefresh = false}) async => session('alice'),
      transport: FakeTransport(
        (_, _) async => throw const SyntheticTransportFailure(
          retryable: true,
          retryAfter: Duration(seconds: 120),
        ),
      ),
    );
    final created = await engine.accept(result('event'));
    for (var i = 0; i < 9; i++) {
      await engine.runOnce();
      final row = (await journal.list()).single;
      if (i < 8) {
        expect(row.status, 'retryScheduled');
        expect(
          row.nextAttemptAt - now.millisecondsSinceEpoch,
          greaterThanOrEqualTo(120000),
        );
      }
      if (i == 8) {
        await expectLater(
          engine.retryNow(created.clientEventId),
          throwsStateError,
        );
      }
      now = now.add(const Duration(minutes: 3));
    }
    expect((await journal.list()).single.status, 'retryNeeded');
    expect(
      (await journal.list()).single.idempotencyKey,
      created.idempotencyKey,
    );
    await engine.retryNow(created.clientEventId);
    expect((await journal.list()).single.status, 'queued');
  });

  test(
    'account changes prevent submission and in-flight resolution is retained',
    () async {
      var current = 'alice';
      final journal = MemoryJournal();
      final pending = Completer<SyntheticResponse>();
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        session: ({forceRefresh = false}) async => session(current),
        transport: FakeTransport((_, _) => pending.future),
      );
      final created = await engine.accept(result('event'));
      current = 'bob';
      await engine.runOnce();
      expect((await journal.list()).single.status, 'queued');
      current = 'alice';
      final submitting = engine.runOnce();
      await Future<void>.delayed(Duration.zero);
      await engine.requestResolution(created.clientEventId);
      pending.complete(
        const SyntheticResponse('synthetic-server-id', 'active'),
      );
      await submitting;
      final row = (await journal.list()).single;
      expect(row.status, 'queued');
      expect(row.resolveRequested, isTrue);
    },
  );

  test(
    'resolution during preparation prevents an obsolete submission',
    () async {
      final journal = DelayedPrepareJournal();
      var calls = 0;
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport((_, _) async {
          calls++;
          return const SyntheticResponse('synthetic', 'active');
        }),
      );
      final entry = await engine.accept(result('race'));
      final sending = engine.runOnce();
      await journal.entered.future;
      await engine.requestResolution(entry.clientEventId);
      journal.release.complete();
      await sending;
      expect(calls, 0);
      expect((await journal.list()).single.resolveRequested, isTrue);
      expect((await journal.list()).single.status, 'queued');
    },
  );

  test(
    'late Retry-After is retained when resolution races with a response',
    () async {
      final journal = MemoryJournal();
      final pending = Completer<SyntheticResponse>();
      final now = DateTime.utc(2026);
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        now: () => now,
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport((_, _) => pending.future),
      );
      final entry = await engine.accept(result('retry-race'));
      final sending = engine.runOnce();
      await Future<void>.delayed(Duration.zero);
      await engine.requestResolution(entry.clientEventId);
      pending.completeError(
        const SyntheticTransportFailure(
          retryable: true,
          retryAfter: Duration(seconds: 120),
        ),
      );
      await sending;
      final row = (await journal.list()).single;
      expect(row.resolveRequested, isTrue);
      expect(row.status, 'retryScheduled');
      expect(
        row.nextAttemptAt,
        now.add(const Duration(seconds: 120)).millisecondsSinceEpoch,
      );
    },
  );

  test(
    'offline pause permits durable creation without attempting delivery',
    () async {
      var calls = 0;
      final journal = MemoryJournal();
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport((_, _) async {
          calls++;
          return const SyntheticResponse('synthetic', 'active');
        }),
      );
      await engine.resume();
      await engine.pauseForOffline();
      await engine.accept(result('offline-event'));
      await Future<void>.delayed(Duration.zero);
      expect(calls, 0);
      expect((await journal.list()).single.status, 'queued');
      await engine.resume();
      expect(calls, 1);
      expect((await journal.list()).single.status, 'serverAccepted');
      engine.interrupt();
    },
  );

  test('401 refreshes an emulator token once', () async {
    var refreshes = 0, calls = 0;
    final journal = MemoryJournal();
    final engine = SyntheticQueueEngine(
      ownerUid: 'alice',
      journal: journal,
      session: ({forceRefresh = false}) async {
        if (forceRefresh) refreshes++;
        return session('alice');
      },
      transport: FakeTransport((_, _) async {
        calls++;
        if (calls == 1) {
          throw const SyntheticTransportFailure(unauthenticated: true);
        }
        return const SyntheticResponse('synthetic-server-id', 'active');
      }),
    );
    await engine.accept(result('event'));
    await engine.runOnce();
    expect(refreshes, 1);
    expect((await journal.list()).single.status, 'serverAccepted');
  });

  test(
    'interruption prevents a late response from crossing a resumed session',
    () async {
      final journal = MemoryJournal();
      final first = Completer<SyntheticResponse>();
      var requests = 0;
      final engine = SyntheticQueueEngine(
        ownerUid: 'alice',
        journal: journal,
        session: ({forceRefresh = false}) async => session('alice'),
        transport: FakeTransport((_, _) {
          requests++;
          if (requests == 1) return first.future;
          return Future.value(const SyntheticResponse('reconciled', 'active'));
        }),
      );
      await engine.accept(result('event'));
      final sending = engine.runOnce();
      await Future<void>.delayed(Duration.zero);
      engine.interrupt();
      final resuming = engine.resume();
      first.complete(const SyntheticResponse('late', 'active'));
      await sending;
      await resuming;
      expect((await journal.list()).single.serverId, isNot('late'));
      expect((await journal.list()).single.serverId, 'reconciled');
      engine.interrupt();
    },
  );

  testWidgets('test queue shows Retry Needed and preserves the item on retry', (
    tester,
  ) async {
    final journal = MemoryJournal();
    final engine = SyntheticQueueEngine(
      ownerUid: 'alice',
      journal: journal,
      session: ({forceRefresh = false}) async => session('alice'),
      transport: FakeTransport(
        (_, _) async => const SyntheticResponse('synthetic', 'active'),
      ),
    );
    final record = await engine.accept(result('retry-ui'));
    await journal.update(record.clientEventId, {'status': 'retryNeeded'});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syntheticQueueEngineProvider.overrideWithValue(engine),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.test', verified: true),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SyntheticQueuePanel()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry Needed'), findsOneWidget);
    expect(find.text('No real emergency alerts are sent.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Queued locally'), findsOneWidget);
    expect((await journal.list()).single.idempotencyKey, record.idempotencyKey);
    await tester.pumpWidget(const SizedBox());
    engine.interrupt();
  });
}
