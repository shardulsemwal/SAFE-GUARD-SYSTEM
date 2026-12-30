import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/data/auth_repository.dart';
import '../monitoring/detection_engine.dart';
import '../sos/synthetic_queue_engine.dart';

enum VerificationOutcome { safe, helpRequested, expired, interrupted }

enum SyntheticSaveStatus { unavailable, saving, saved, failed }

sealed class VerificationResult {
  const VerificationResult._({
    required this.eventId,
    required this.mode,
    required this.outcome,
    required this.finishedAt,
  });
  final String eventId;
  final MonitoringMode mode;
  final VerificationOutcome outcome;
  final DateTime finishedAt;
}

final class LiveVerificationResult extends VerificationResult {
  const LiveVerificationResult({
    required super.eventId,
    required super.outcome,
    required super.finishedAt,
  }) : super._(mode: MonitoringMode.live);
}

final class SyntheticVerificationResult extends VerificationResult {
  const SyntheticVerificationResult({
    required super.eventId,
    required super.outcome,
    required super.finishedAt,
  }) : super._(mode: MonitoringMode.simulation);
}

abstract interface class VerificationFeedback {
  Future<void> start();
  Future<void> stop();
}

class NativeVerificationFeedback implements VerificationFeedback {
  static const _channel = MethodChannel('safeguard/verification_feedback');
  @override
  Future<void> start() async {
    try {
      await _channel.invokeMethod<void>('start');
    } on PlatformException {
      /* Best effort. */
    } on MissingPluginException {
      /* Unsupported platform. */
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      /* Best effort. */
    } on MissingPluginException {
      /* Unsupported platform. */
    }
  }
}

final verificationFeedbackProvider = Provider<VerificationFeedback>(
  (ref) => NativeVerificationFeedback(),
);

// Only a separately configured debug/emulator harness may override this.
final syntheticResultSinkProvider =
    Provider<Future<void> Function(SyntheticVerificationResult)?>((ref) {
      if (!kDebugMode) return null;
      final engine = ref.watch(syntheticQueueEngineProvider);
      if (engine == null) return null;
      return (result) async {
        await engine.accept(result);
      };
    });

class VerificationController extends ChangeNotifier
    with WidgetsBindingObserver {
  VerificationController({
    required this.feedback,
    this.duration = const Duration(seconds: 5),
    this.syntheticResultSink,
    Duration Function()? monotonicNow,
  }) : assert(duration > Duration.zero) {
    final stopwatch = Stopwatch()..start();
    _now = monotonicNow ?? (() => stopwatch.elapsed);
    WidgetsBinding.instance.addObserver(this);
  }
  final VerificationFeedback feedback;
  final Future<void> Function(SyntheticVerificationResult)? syntheticResultSink;
  final Duration duration;
  late final Duration Function() _now;
  PotentialAccidentEvent? event;
  VerificationResult? result;
  SyntheticSaveStatus saveStatus = SyntheticSaveStatus.unavailable;
  Duration? _deadline;
  Timer? _timer;
  Timer? _deadlineTimer;
  bool _disposed = false;
  final Set<String> _seen = {};

  bool get visible => event != null;
  bool get counting => event != null && result == null;
  Duration get remaining {
    if (!counting) return Duration.zero;
    final left = _deadline! - _now();
    return left.isNegative ? Duration.zero : left;
  }

  int get secondsRemaining => (remaining.inMilliseconds / 1000).ceil();

  bool begin(PotentialAccidentEvent candidate) {
    if (_disposed ||
        visible ||
        _seen.contains(candidate.id) ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return false;
    }
    _seen.add(candidate.id);
    event = candidate;
    result = null;
    saveStatus = SyntheticSaveStatus.unavailable;
    _deadline = _now() + duration;
    unawaited(feedback.start().catchError((Object _) {}));
    _deadlineTimer = Timer(duration, refresh);
    _timer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => refresh(),
    );
    notifyListeners();
    return true;
  }

  void refresh() {
    if (!counting || _disposed) return;
    if (_now() >= _deadline!) {
      _finish(VerificationOutcome.expired);
    } else {
      notifyListeners();
    }
  }

  void choose(VerificationOutcome outcome) {
    if (!counting || _disposed) return;
    if (outcome != VerificationOutcome.safe &&
        outcome != VerificationOutcome.helpRequested) {
      throw ArgumentError.value(outcome, 'outcome');
    }
    _finish(_now() >= _deadline! ? VerificationOutcome.expired : outcome);
  }

  void _finish(VerificationOutcome outcome) {
    if (!counting) return;
    _timer?.cancel();
    _timer = null;
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    unawaited(feedback.stop().catchError((Object _) {}));
    final finishedAt = DateTime.now().toUtc();
    result = event!.mode == MonitoringMode.simulation
        ? SyntheticVerificationResult(
            eventId: event!.id,
            outcome: outcome,
            finishedAt: finishedAt,
          )
        : LiveVerificationResult(
            eventId: event!.id,
            outcome: outcome,
            finishedAt: finishedAt,
          );
    final completed = result;
    if (kDebugMode &&
        completed is SyntheticVerificationResult &&
        (outcome == VerificationOutcome.expired ||
            outcome == VerificationOutcome.helpRequested) &&
        syntheticResultSink != null) {
      saveStatus = SyntheticSaveStatus.saving;
      unawaited(_save(completed));
    }
    notifyListeners();
  }

  Future<void> _save(SyntheticVerificationResult completed) async {
    try {
      await syntheticResultSink!(completed);
      if (!_disposed && identical(result, completed)) {
        saveStatus = SyntheticSaveStatus.saved;
        notifyListeners();
      }
    } catch (_) {
      if (!_disposed && identical(result, completed)) {
        saveStatus = SyntheticSaveStatus.failed;
        notifyListeners();
      }
    }
  }

  void retrySyntheticSave() {
    final completed = result;
    if (_disposed ||
        saveStatus != SyntheticSaveStatus.failed ||
        completed is! SyntheticVerificationResult ||
        syntheticResultSink == null) {
      return;
    }
    saveStatus = SyntheticSaveStatus.saving;
    notifyListeners();
    unawaited(_save(completed));
  }

  void interrupt() {
    if (counting) _finish(VerificationOutcome.interrupted);
  }

  void dismiss() {
    if (counting || _disposed) return;
    event = null;
    result = null;
    saveStatus = SyntheticSaveStatus.unavailable;
    _deadline = null;
    notifyListeners();
  }

  void signOut() {
    interrupt();
    dismiss();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) interrupt();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _timer?.cancel();
    _deadlineTimer?.cancel();
    unawaited(feedback.stop().catchError((Object _) {}));
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final verificationControllerProvider = Provider<VerificationController>((ref) {
  final controller = VerificationController(
    feedback: ref.watch(verificationFeedbackProvider),
    syntheticResultSink: ref.watch(syntheticResultSinkProvider),
  );
  ref.listen(authSessionProvider, (_, next) {
    if (next.hasValue && next.value == null) controller.signOut();
  });
  ref.onDispose(controller.dispose);
  return controller;
});
