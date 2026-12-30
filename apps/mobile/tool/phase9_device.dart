// Separate debug-only entry point. Never initializes the production Firebase app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeguard/features/shell/presentation/dashboard_shell.dart';
import 'package:safeguard/features/sos/manual_test_sos.dart';
import 'package:safeguard/features/sos/synthetic_journal.dart';
import 'package:safeguard/features/sos/synthetic_queue_engine.dart';
import 'package:safeguard/features/verification/verification_controller.dart';

const endpoint = String.fromEnvironment('SAFEGUARD_TEST_ENDPOINT');
const _storage = FlutterSecureStorage(
  iOptions: IOSOptions(
    accountName: 'safeguard-phase9-device-test',
    accessibility: KeychainAccessibility.unlocked_this_device,
    synchronizable: false,
  ),
);

/// A repeated save attempt keeps the same event until another event is
/// explicitly prepared. Existing entries require an explicit new-event action.
class SyntheticCreationGate {
  bool _additionalAllowed = false;
  String? _pendingId;

  bool canCreate({required bool hasEntries}) =>
      !hasEntries || _additionalAllowed;

  String eventId({required bool hasEntries}) {
    if (!canCreate(hasEntries: hasEntries)) {
      throw StateError('Prepare a separate test incident first');
    }
    return _pendingId ??= newSyntheticUuid();
  }

  void saved() => _additionalAllowed = false;

  void prepareAnother() {
    _pendingId = null;
    _additionalAllowed = true;
  }
}

class SyntheticCreationControls extends StatelessWidget {
  const SyntheticCreationControls({
    super.key,
    required this.gate,
    required this.hasEntries,
    required this.busy,
    required this.online,
    required this.onCreate,
    required this.onPrepareAnother,
    required this.onRepeat,
  });
  final SyntheticCreationGate gate;
  final bool hasEntries, busy, online;
  final VoidCallback onCreate, onPrepareAnother, onRepeat;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      FilledButton(
        onPressed: busy || online || !gate.canCreate(hasEntries: hasEntries)
            ? null
            : onCreate,
        child: const Text('Queue synthetic incident'),
      ),
      if (hasEntries)
        TextButton(
          onPressed: busy || online ? null : onPrepareAnother,
          child: const Text('Prepare another separate test incident'),
        ),
      OutlinedButton(
        onPressed: busy || online || !hasEntries ? null : onRepeat,
        child: const Text('Repeat first test event'),
      ),
    ],
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isIOS ||
      !const bool.fromEnvironment('SAFEGUARD_PHASE9_DEVICE_TEST')) {
    runApp(const MaterialApp(home: Text('Test mode unavailable')));
    return;
  }
  runApp(
    const ProviderScope(
      child: MaterialApp(debugShowCheckedModeBanner: false, home: DeviceTest()),
    ),
  );
}

class DeviceTest extends StatefulWidget {
  const DeviceTest({super.key});
  @override
  State<DeviceTest> createState() => _DeviceTestState();
}

class _DeviceTestState extends State<DeviceTest> with WidgetsBindingObserver {
  final _code = TextEditingController();
  final _creationGate = SyntheticCreationGate();
  Dio? _client;
  SyntheticSession? _identity;
  String? _pairingSession;
  SqlCipherSyntheticJournal? _journal;
  SyntheticQueueEngine? _engine;
  bool _busy = false, _online = false;
  bool _foreground = true;
  bool _refreshing = false;
  int _generation = 0;
  Timer? _statusTimer;
  String _message = 'Offline test mode. No real alerts are sent.';
  List<SyntheticQueueRecord> _entries = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _busy = true;
    _restore().whenComplete(() {
      if (mounted) setState(() => _busy = false);
    });
    _statusTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!_foreground || _engine == null || _busy || _refreshing || !_online) {
        return;
      }
      _refreshing = true;
      try {
        await _refresh();
      } catch (_) {
        _message = 'Test queue unavailable. Check pairing and refresh.';
      } finally {
        _refreshing = false;
        if (mounted) setState(() {});
      }
    });
  }

  Future<void> _restore() async {
    try {
      final uri = Uri.parse(endpoint);
      // Constructor rejects non-HTTPS and non-private hosts before any request.
      PrivateSyntheticTransport(uri);
      _client = Dio(
        BaseOptions(
          baseUrl: uri.toString(),
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          followRedirects: false,
        ),
      );
      final saved = await _storage.read(key: 'phase9-session');
      if (saved == null) {
        if (mounted) setState(() {});
        return;
      }
      final data = jsonDecode(saved) as Map<String, dynamic>;
      final identity = SyntheticSession.fromEmulatorToken(
        data['token'] as String,
      );
      if (identity.uid != 'synthetic-device-owner' ||
          data['session'] is! String) {
        throw StateError('Test identity rejected');
      }
      _pairingSession = data['session'] as String;
      _identity = identity;
      await _openJournal();
      await _refresh();
    } catch (_) {
      _message = 'Test session unavailable. Pair again while online.';
    }
    if (mounted) setState(() {});
  }

  Future<void> _openJournal() async {
    final identity = _identity!;
    _journal = await SqlCipherSyntheticJournal.open(identity.uid);
    final dio = _client!;
    dio.options.headers['X-SafeGuard-Test-Session'] = _pairingSession!;
    _engine = SyntheticQueueEngine(
      ownerUid: identity.uid,
      journal: _journal!,
      transport: PrivateSyntheticTransport(Uri.parse(endpoint), dio: dio),
      session: ({forceRefresh = false}) async {
        if (forceRefresh && _online) await _exchange();
        return _identity;
      },
    );
    await _engine!.pauseForOffline();
  }

  Future<void> _exchange() async {
    final response = await _client!.post<Map<String, dynamic>>('/session');
    final identity = SyntheticSession.fromEmulatorToken(
      response.data!['token'] as String,
    );
    if (identity.uid != 'synthetic-device-owner') {
      throw StateError('Test identity rejected');
    }
    _identity = identity;
    await _storage.write(
      key: 'phase9-session',
      value: jsonEncode({
        'session': _pairingSession,
        'token': response.data!['token'],
      }),
    );
  }

  Future<void> _pair() => _action(() async {
    if (!RegExp(r'^\d{12}$').hasMatch(_code.text)) {
      throw StateError('Invalid code');
    }
    final response = await _client!.post<Map<String, dynamic>>(
      '/pair',
      data: {'code': _code.text},
    );
    final value = response.data?['session'];
    if (value is! String || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(value)) {
      throw StateError('Invalid session');
    }
    _pairingSession = value;
    _client!.options.headers['X-SafeGuard-Test-Session'] = value;
    await _exchange();
    await _openJournal();
    _code.clear();
    _message = 'Paired. Offline test mode is active.';
  });

  Future<void> _action(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _refresh();
    } catch (_) {
      _message = 'Test action failed. No real alert was sent.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _refresh() async {
    final engine = _engine;
    if (engine == null) return;
    final entries = await engine.visibleEntries();
    if (engine == _engine && mounted) _entries = entries;
  }

  Future<void> _add({bool duplicate = false}) => _action(() async {
    if (_online) throw StateError('Use offline mode');
    if (duplicate && _entries.isEmpty) {
      throw StateError('No test incident to repeat');
    }
    final id = duplicate
        ? _entries.first.sourceEventId
        : _creationGate.eventId(hasEntries: _entries.isNotEmpty);
    await _engine!.accept(
      SyntheticVerificationResult(
        eventId: id,
        outcome: VerificationOutcome.expired,
        finishedAt: DateTime.now().toUtc(),
      ),
    );
    if (!duplicate) _creationGate.saved();
    _message = duplicate
        ? 'Duplicate test event checked.'
        : 'Synthetic incident saved locally.';
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _generation++;
    if (!_foreground) {
      _engine?.interrupt();
      _online = false;
      _message = 'Test transport paused. Choose Go online to retry.';
    } else if (_engine != null) {
      unawaited(_recoverOffline(_engine!));
    }
    if (mounted) setState(() {});
  }

  Future<void> _recoverOffline(SyntheticQueueEngine engine) async {
    try {
      await engine.pauseForOffline();
      await _refresh();
    } catch (_) {
      _message = 'Unable to recover test queue. Refresh to retry.';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _engine?.interrupt();
    _journal?.close();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DashboardHome.synthetic(
    panel: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Synthetic incidents only. No real alerts or location are sent.',
        ),
        Text(_message),
        if (_engine?.failureStatus != null)
          const Text('Storage unavailable. Test submission is unconfirmed.'),
        if (_engine == null) ...[
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'One-time pairing code',
            ),
          ),
          FilledButton(
            onPressed: _busy || _client == null ? null : _pair,
            child: const Text('Pair test device'),
          ),
        ] else ...[
          Text(_online ? 'Test transport: online' : 'Test transport: offline'),
          const SizedBox(height: 12),
          ManualTestSos(
            engine: _engine!,
            entries: _entries,
            busy: _busy,
            onSaved: () async {
              await _refresh();
              if (mounted) setState(() {});
            },
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _action(() async {
                    if (_online) {
                      _online = false;
                      await _engine!.pauseForOffline();
                      _message = 'Offline test mode.';
                    } else {
                      final generation = _generation;
                      await _exchange();
                      if (!_foreground || generation != _generation) return;
                      _online = true;
                      await _engine!.resume();
                      if (_foreground && generation == _generation) {
                        _message = 'Test transport online.';
                      }
                    }
                  }),
            child: Text(_online ? 'Go offline' : 'Go online'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => _action(_refresh),
            child: const Text('Refresh test status'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _action(() async {
                    _engine?.interrupt();
                    await _journal?.close();
                    _journal = null;
                    _engine = null;
                    _identity = null;
                    _pairingSession = null;
                    _online = false;
                    _client?.options.headers.remove('X-SafeGuard-Test-Session');
                    await _storage.delete(key: 'phase9-session');
                    _message = 'Test pairing removed. The encrypted test queue is preserved.';
                  }),
            child: const Text('Forget test pairing'),
          ),
          for (final entry in [
            ..._entries.where((e) => e.isManual && e.status != 'resolved'),
            ..._entries.where((e) => !e.isManual || e.status == 'resolved'),
          ])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Text(
                      entry.isManual
                          ? 'Manual TEST SOS'
                          : 'Phase 9 test incident',
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(testRequestStatus(entry)),
                    ),
                    Text(entry.activatedAt),
                    if (entry.status == 'retryNeeded' ||
                        entry.status == 'blocked')
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _action(
                                () => _engine!.retryNow(entry.clientEventId),
                              ),
                        child: const Text('Retry test incident'),
                      ),
                    if (entry.status != 'resolved' && !entry.resolveRequested)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _action(
                                () => _engine!.requestResolution(
                                  entry.clientEventId,
                                ),
                              ),
                        child: Text(
                          entry.isManual
                              ? 'I’m safe · Resolve TEST SOS'
                              : 'Resolve test incident',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const Divider(),
          const Text('Phase 9 · Synthetic replay controls'),
          SyntheticCreationControls(
            gate: _creationGate,
            hasEntries: _entries.isNotEmpty,
            busy:
                _busy ||
                _entries.any((e) => e.isManual && e.status != 'resolved'),
            online: _online,
            onCreate: () => unawaited(_add()),
            onPrepareAnother: () => setState(_creationGate.prepareAnother),
            onRepeat: () => unawaited(_add(duplicate: true)),
          ),
        ],
      ],
    ),
  );
}
