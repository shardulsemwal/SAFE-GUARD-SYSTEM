import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../auth/data/auth_repository.dart';
import '../location/location_controller.dart';
import '../verification/verification_controller.dart';
import 'detection_engine.dart';

enum MonitoringStatus {
  stopped,
  starting,
  active,
  degraded,
  candidate,
  interrupted,
}

abstract interface class MotionGateway {
  Stream<UserAccelerometerEvent> acceleration(Duration samplingPeriod);
  Stream<GyroscopeEvent> rotation(Duration samplingPeriod);
}

class PluginMotionGateway implements MotionGateway {
  @override
  Stream<UserAccelerometerEvent> acceleration(Duration samplingPeriod) =>
      userAccelerometerEventStream(samplingPeriod: samplingPeriod);
  @override
  Stream<GyroscopeEvent> rotation(Duration samplingPeriod) =>
      gyroscopeEventStream(samplingPeriod: samplingPeriod);
}

final motionGatewayProvider = Provider<MotionGateway>(
  (ref) => PluginMotionGateway(),
);

class MonitoringController extends ChangeNotifier with WidgetsBindingObserver {
  MonitoringController(
    this.location, {
    this.config = const DetectionConfig(),
    MotionGateway? motion,
    this.onCandidate,
  }) : motion = motion ?? PluginMotionGateway() {
    WidgetsBinding.instance.addObserver(this);
  }
  final LocationController location;
  final MotionGateway motion;
  final void Function(PotentialAccidentEvent)? onCandidate;
  final DetectionConfig config;
  MonitoringStatus status = MonitoringStatus.stopped;
  MonitoringMode? mode;
  PotentialAccidentEvent? event;
  bool gpsAvailable = false,
      accelerometerAvailable = false,
      gyroscopeAvailable = false;
  StreamSubscription<UserAccelerometerEvent>? _accel;
  StreamSubscription<GyroscopeEvent>? _gyro;
  StreamSubscription<Position>? _gps;
  Timer? _watchdog;
  DetectionEngine? _engine;
  Stopwatch? _clock;
  Duration? _gpsReceived;
  DateTime? _lastAccelerationTimestamp, _lastRotationTimestamp;
  int _generation = 0;
  bool _ownsGps = false, _disposed = false;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool get active =>
      status != MonitoringStatus.stopped &&
      status != MonitoringStatus.interrupted;
  void _interrupt(int generation) {
    if (!_current(generation)) return;
    stop();
    status = MonitoringStatus.interrupted;
    _notify();
  }

  void _update(Duration at) {
    final engine = _engine;
    if (engine == null) return;
    accelerometerAvailable = engine.accelerationFresh(at);
    gyroscopeAvailable = engine.rotationFresh(at);
    gpsAvailable =
        _gpsReceived != null &&
        at >= _gpsReceived! &&
        at - _gpsReceived! <= config.gpsStaleAfter;
    if (!engine.sensorsFresh(at)) {
      if (status != MonitoringStatus.candidate) {
        status = MonitoringStatus.degraded;
      }
    } else if (status != MonitoringStatus.candidate) {
      status = MonitoringStatus.active;
    }
    if (engine.candidate(at) && event == null) {
      final random = Random.secure();
      final id = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      event = PotentialAccidentEvent(
        id: id,
        detectedAt: DateTime.now().toUtc(),
        mode: mode!,
        gpsAvailable: gpsAvailable,
        speedDropObserved: gpsAvailable && engine.speedDropNear(at),
      );
      status = MonitoringStatus.candidate;
      final candidate = event!;
      if (onCandidate != null) {
        onCandidate!(candidate);
        stop();
        return;
      }
    }
    _notify();
  }

  bool _current(int generation) =>
      !_disposed && generation == _generation && active;
  bool _validTimestamp(DateTime timestamp) {
    final age = DateTime.now().difference(timestamp);
    return age >= const Duration(seconds: -1) && age <= config.sensorStaleAfter;
  }

  Duration _measurementTime(DateTime timestamp, Duration now) {
    final age = DateTime.now().difference(timestamp);
    return age.isNegative ? now : now - age;
  }

  Future<void> startLive() async {
    if (active ||
        location.tracking ||
        location.stopping ||
        _disposed ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return;
    }
    final generation = ++_generation;
    mode = MonitoringMode.live;
    status = MonitoringStatus.starting;
    location.setMonitoringActive(true);
    _engine = DetectionEngine(config);
    _clock = Stopwatch()..start();
    _notify();
    _accel = motion
        .acceleration(config.samplingPeriod)
        .listen(
          (sample) {
            if (!_current(generation) ||
                !_validTimestamp(sample.timestamp) ||
                !sample.x.isFinite ||
                !sample.y.isFinite ||
                !sample.z.isFinite ||
                (_lastAccelerationTimestamp != null &&
                    !sample.timestamp.isAfter(_lastAccelerationTimestamp!))) {
              return;
            }
            _lastAccelerationTimestamp = sample.timestamp;
            accelerometerAvailable = true;
            final t = _clock!.elapsed;
            _engine!.acceleration(
              _measurementTime(sample.timestamp, t),
              sample.x,
              sample.y,
              sample.z,
            );
            _update(t);
          },
          onError: (_) {
            _interrupt(generation);
          },
          onDone: () => _interrupt(generation),
        );
    _gyro = motion
        .rotation(config.samplingPeriod)
        .listen(
          (sample) {
            if (!_current(generation) ||
                !_validTimestamp(sample.timestamp) ||
                !sample.x.isFinite ||
                !sample.y.isFinite ||
                !sample.z.isFinite ||
                (_lastRotationTimestamp != null &&
                    !sample.timestamp.isAfter(_lastRotationTimestamp!))) {
              return;
            }
            _lastRotationTimestamp = sample.timestamp;
            gyroscopeAvailable = true;
            final t = _clock!.elapsed;
            _engine!.rotation(
              _measurementTime(sample.timestamp, t),
              sample.x,
              sample.y,
              sample.z,
            );
            _update(t);
          },
          onError: (_) {
            _interrupt(generation);
          },
          onDone: () => _interrupt(generation),
        );
    _watchdog = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_current(generation)) _update(_clock!.elapsed);
    });
    // Do not prompt for GPS: use it only if the user already granted foreground access.
    try {
      final gateway = location.gateway;
      final enabled = await gateway.servicesEnabled();
      if (!_current(generation) || !enabled) return;
      final permission = await gateway.checkPermission();
      if (!_current(generation) ||
          (permission != LocationPermission.whileInUse &&
              permission != LocationPermission.always)) {
        return;
      }
      final precision = await gateway.accuracy();
      if (!_current(generation) ||
          precision != LocationAccuracyStatus.precise ||
          !location.claimForMonitoring()) {
        return;
      }
      _ownsGps = true;
      _gps = gateway.positions().listen(
        (position) {
          if (!_current(generation)) return;
          final age = DateTime.now().toUtc().difference(
            position.timestamp.toUtc(),
          );
          if (position.hasSpeed &&
              position.hasSpeedAccuracy &&
              position.speed.isFinite &&
              position.speed >= 0 &&
              position.speedAccuracy.isFinite &&
              position.speedAccuracy >= 0 &&
              position.speedAccuracy <= config.maxSpeedAccuracy &&
              age >= Duration.zero &&
              age <= config.gpsStaleAfter) {
            final t = _clock!.elapsed;
            final measured = t - age;
            _gpsReceived = measured;
            _engine!.speed(measured, position.speed);
            _update(t);
          } else {
            _gpsReceived = null;
            _update(_clock!.elapsed);
          }
        },
        onError: (_) {
          if (!_current(generation)) return;
          _gpsReceived = null;
          gpsAvailable = false;
          _notify();
        },
      );
    } catch (_) {
      if (!_current(generation)) return;
      gpsAvailable = false;
      _notify();
    }
  }

  Future<void> runSimulation() async {
    if (!kDebugMode ||
        active ||
        _disposed ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return;
    }
    final generation = ++_generation;
    mode = MonitoringMode.simulation;
    status = MonitoringStatus.starting;
    _engine = DetectionEngine(config);
    _clock = Stopwatch()..start();
    _notify();
    // Fixed synthetic trace; no device sensor or location subscriptions.
    final samples = <(Duration, double, double)>[
      (const Duration(milliseconds: 10), 0, 0),
      (const Duration(milliseconds: 80), config.accelerationThreshold * 1.5, 0),
      (const Duration(milliseconds: 150), 0, config.rotationThreshold * 1.5),
    ];
    for (final (at, acceleration, rotation) in samples) {
      await Future<void>.delayed(const Duration(milliseconds: 70));
      if (!_current(generation)) return;
      _engine!.acceleration(at, acceleration, 0, 0);
      _engine!.rotation(at, rotation, 0, 0);
      _update(at);
    }
  }

  void dismiss() {
    event = null;
    if (mode == MonitoringMode.simulation) {
      stop();
    } else if (active) {
      status = MonitoringStatus.active;
      _notify();
    }
  }

  void stop() {
    _generation++;
    if (mode == MonitoringMode.live) location.setMonitoringActive(false);
    _accel?.cancel();
    _gyro?.cancel();
    final gps = _gps;
    final ownsGps = _ownsGps;
    if (ownsGps && gps != null) {
      unawaited(gps.cancel().whenComplete(location.releaseFromMonitoring));
    } else {
      if (gps != null) unawaited(gps.cancel());
      if (ownsGps) location.releaseFromMonitoring();
    }
    _watchdog?.cancel();
    _accel = null;
    _gyro = null;
    _gps = null;
    _watchdog = null;
    _clock?.stop();
    _clock = null;
    _engine = null;
    _ownsGps = false;
    _gpsReceived = null;
    _lastAccelerationTimestamp = null;
    _lastRotationTimestamp = null;
    gpsAvailable = false;
    accelerometerAvailable = false;
    gyroscopeAvailable = false;
    event = null;
    mode = null;
    status = MonitoringStatus.stopped;
    _notify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && active) stop();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final monitoringControllerProvider = Provider.autoDispose<MonitoringController>(
  (ref) {
    final controller = MonitoringController(
      ref.watch(locationControllerProvider),
      motion: ref.watch(motionGatewayProvider),
      onCandidate: (event) =>
          ref.read(verificationControllerProvider).begin(event),
    );
    ref.listen(authSessionProvider, (_, next) {
      if (next.hasValue && next.value == null) controller.stop();
    });
    ref.onDispose(controller.dispose);
    return controller;
  },
);
