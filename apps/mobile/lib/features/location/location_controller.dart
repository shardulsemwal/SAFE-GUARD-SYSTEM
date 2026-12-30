import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../auth/data/auth_repository.dart';

const locationTimeout = Duration(seconds: 10);
const locationFreshness = Duration(minutes: 2);
const locationUpdateTarget = Duration(seconds: 10);

enum LocationViewStatus {
  idle,
  stopped,
  checking,
  fresh,
  stale,
  lastKnown,
  servicesDisabled,
  denied,
  deniedOrRestricted,
  timedOut,
  unavailable,
}

enum LocationPrecision { precise, approximate, unknown }

// Coordinates exist in memory only and are never printed or serialized.
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
    required this.precision,
  });
  final double latitude, longitude;
  final double? accuracyMeters;
  final DateTime capturedAt;
  final LocationPrecision precision;
}

class LocationViewState {
  const LocationViewState(this.status, [this.fix]);
  final LocationViewStatus status;
  final LocationFix? fix;
}

abstract interface class LocationGateway {
  Future<bool> servicesEnabled();
  Future<LocationPermission> checkPermission();
  Future<LocationPermission> requestPermission();
  Future<LocationAccuracyStatus> accuracy();
  Stream<Position> positions();
  Future<Position?> lastKnown();
  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
}

class GeolocatorGateway implements LocationGateway {
  // Validate the native timestamp before Position.fromMap can substitute now.
  // These channel names are specific to the pinned geolocator platform plugins.
  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;
  @visibleForTesting
  static Position positionFromNative(dynamic raw) {
    if (raw is! Map ||
        raw['timestamp'] is! num ||
        !(raw['timestamp'] as num).isFinite ||
        (raw['timestamp'] as num) <= 0) {
      throw StateError('Location timestamp unavailable');
    }
    return Position.fromMap(raw);
  }

  @override
  Future<bool> servicesEnabled() => Geolocator.isLocationServiceEnabled();
  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();
  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();
  @override
  Future<LocationAccuracyStatus> accuracy() => Geolocator.getLocationAccuracy();
  @override
  Stream<Position> positions() {
    final LocationSettings settings =
        defaultTargetPlatform == TargetPlatform.iOS
        ? AppleSettings(
            accuracy: LocationAccuracy.high,
            allowBackgroundLocationUpdates: false,
          )
        : AndroidSettings(accuracy: LocationAccuracy.high);
    final channel = EventChannel(
      _ios
          ? 'flutter.baseflow.com/geolocator_updates_apple'
          : 'flutter.baseflow.com/geolocator_updates_android',
    );
    return channel
        .receiveBroadcastStream(settings.toJson())
        .map(positionFromNative);
  }

  @override
  Future<Position?> lastKnown() async {
    final channel = MethodChannel(
      _ios
          ? 'flutter.baseflow.com/geolocator_apple'
          : 'flutter.baseflow.com/geolocator_android',
    );
    final raw = await channel.invokeMethod<dynamic>('getLastKnownPosition', {
      'forceLocationManager': false,
    });
    return raw == null ? null : positionFromNative(raw);
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();
  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}

class _Cancelled implements Exception {}

enum _Phase { idle, checking, permission, acquiring }

class LocationController extends ChangeNotifier with WidgetsBindingObserver {
  LocationController(
    this.gateway, {
    this.timeout = locationTimeout,
    this.freshness = locationFreshness,
    this.updateTarget = locationUpdateTarget,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    if (updateTarget <= Duration.zero) {
      throw ArgumentError.value(updateTarget, 'updateTarget');
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }
  final LocationGateway gateway;
  final Duration timeout, freshness, updateTarget;
  final DateTime Function() _now;
  LocationViewState state = const LocationViewState(LocationViewStatus.idle);
  bool _foreground = true, _disposed = false, _busy = false;
  bool _tracking = false, _monitoringActive = false;
  bool get tracking => _tracking;
  bool get monitoringActive => _monitoringActive;
  bool get stopping => _cancelling != null;
  // Reserve before monitoring checks access, even if speed is unavailable.
  // Opening a location prompt during live monitoring would interrupt it.
  void setMonitoringActive(bool active) {
    if (_disposed || _monitoringActive == active) return;
    _monitoringActive = active;
    notifyListeners();
  }

  bool _monitoringOwnsGps = false;
  bool get monitoringOwnsGps => _monitoringOwnsGps;
  bool claimForMonitoring() {
    if (_disposed ||
        _busy ||
        _tracking ||
        stopping ||
        _monitoringOwnsGps ||
        !_foreground) {
      return false;
    }
    clear();
    _monitoringOwnsGps = true;
    notifyListeners();
    return true;
  }

  void releaseFromMonitoring() {
    if (_disposed || !_monitoringOwnsGps) return;
    _monitoringOwnsGps = false;
    notifyListeners();
  }

  int _generation = 0;
  _Phase _phase = _Phase.idle;
  Completer<void>? _resumed;
  Completer<Position>? _position;
  StreamSubscription<Position>? _subscription;
  Future<void>? _cancelling;
  Timer? _staleTimer, _firstFixTimer, _watchdog;

  bool _valid(int generation) => !_disposed && generation == _generation;
  void _publish(LocationViewStatus status, [LocationFix? fix]) {
    _staleTimer?.cancel();
    _staleTimer = null;
    state = LocationViewState(status, fix);
    if (_disposed) return;
    if (status == LocationViewStatus.fresh && fix != null) {
      final remaining = fix.capturedAt
          .add(freshness)
          .difference(_now().toUtc());
      _staleTimer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
        if (!_disposed &&
            _foreground &&
            identical(state.fix, fix) &&
            state.status == LocationViewStatus.fresh) {
          _publish(LocationViewStatus.stale, fix);
        }
      });
    }
    notifyListeners();
  }

  bool _allowed(LocationPermission p) =>
      p == LocationPermission.whileInUse || p == LocationPermission.always;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      final waiter = _resumed;
      _resumed = null;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      // Permission dialogs can temporarily move the app out of the foreground.
      // Keep only the pending permission request and wait for resume before acquiring.
      if (_phase == _Phase.permission &&
          (!_tracking || state == AppLifecycleState.inactive)) {
        return;
      }
      if (_tracking) {
        stopTracking();
      } else if (this.state.status != LocationViewStatus.stopped) {
        clear();
      }
    }
  }

  Future<bool> _waitForForeground(int generation) async {
    if (!_foreground && _valid(generation)) {
      _resumed ??= Completer<void>();
      await _resumed!.future;
    }
    return _valid(generation) && _foreground;
  }

  void stopTracking() {
    if (_tracking) _end(LocationViewStatus.stopped);
  }

  void clear() => _end(LocationViewStatus.idle);

  void _end(LocationViewStatus status) {
    _generation++;
    _tracking = false;
    _busy = false;
    _phase = _Phase.idle;
    _firstFixTimer?.cancel();
    _firstFixTimer = null;
    _watchdog?.cancel();
    _watchdog = null;
    unawaited(_cancelStream());
    final position = _position;
    if (position != null && !position.isCompleted) {
      position.completeError(_Cancelled());
    }
    final waiter = _resumed;
    _resumed = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
    _publish(status);
  }

  // The native EventChannel is shared with one-shot GPS and speed monitoring.
  // Never allow a new owner before cancellation has completed.
  Future<void> _cancelStream() {
    final sub = _subscription;
    if (sub == null) return _cancelling ?? Future.value();
    _subscription = null;
    return _cancelling = Future<void>.sync(sub.cancel)
        .catchError((Object _) {
          if (!_disposed) _publish(LocationViewStatus.unavailable);
        })
        .whenComplete(() {
          _cancelling = null;
          if (!_disposed) notifyListeners();
        });
  }

  Future<Position> _oneFix() async {
    final completer = Completer<Position>();
    _position = completer;
    final sub = gateway.positions().listen(
      (position) {
        if (!completer.isCompleted) completer.complete(position);
      },
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) completer.completeError(error, stack);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(StateError('Location unavailable'));
        }
      },
    );
    _subscription = sub;
    try {
      return await completer.future.timeout(timeout);
    } finally {
      if (identical(_position, completer)) _position = null;
      if (identical(_subscription, sub)) await _cancelStream();
    }
  }

  LocationFix? _fix(Position p, LocationPrecision precision) {
    final captured = p.timestamp.toUtc();
    final now = _now().toUtc();
    if (!p.latitude.isFinite ||
        p.latitude < -90 ||
        p.latitude > 90 ||
        !p.longitude.isFinite ||
        p.longitude > 180 ||
        p.longitude < -180 ||
        (p.hasAccuracy && (!p.accuracy.isFinite || p.accuracy < 0)) ||
        captured.millisecondsSinceEpoch <= 0 ||
        captured.isAfter(now)) {
      return null;
    }
    return LocationFix(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyMeters: p.hasAccuracy ? p.accuracy : null,
      capturedAt: captured,
      precision: precision,
    );
  }

  Future<void> check() => _start(continuous: false);
  Future<void> startTracking() => _start(continuous: true);

  Future<void> _start({required bool continuous}) async {
    if (_busy ||
        _tracking ||
        stopping ||
        _disposed ||
        !_foreground ||
        _monitoringOwnsGps ||
        (continuous && _monitoringActive)) {
      return;
    }
    final generation = ++_generation;
    _busy = true;
    _tracking = continuous;
    _phase = _Phase.checking;
    _publish(LocationViewStatus.checking);
    try {
      final enabled = await gateway.servicesEnabled();
      if (!_valid(generation) || !_foreground) return;
      if (!enabled) {
        _publish(LocationViewStatus.servicesDisabled);
        return;
      }
      var permission = await gateway.checkPermission();
      if (!_valid(generation) || !_foreground) return;
      if (permission == LocationPermission.denied) {
        _phase = _Phase.permission;
        permission = await gateway.requestPermission();
        if (!await _waitForForeground(generation)) return;
        _phase = _Phase.checking;
        // Settings can change while the permission dialog is visible.
        if (!await gateway.servicesEnabled()) {
          if (_valid(generation) && _foreground) {
            _publish(LocationViewStatus.servicesDisabled);
          }
          return;
        }
        if (!_valid(generation) || !_foreground) return;
      }
      if (!_allowed(permission)) {
        _publish(
          permission == LocationPermission.denied
              ? LocationViewStatus.denied
              : LocationViewStatus.deniedOrRestricted,
        );
        return;
      }
      var precision = LocationPrecision.unknown;
      try {
        final status = await gateway.accuracy();
        precision = switch (status) {
          LocationAccuracyStatus.reduced => LocationPrecision.approximate,
          LocationAccuracyStatus.precise => LocationPrecision.precise,
          LocationAccuracyStatus.unknown => LocationPrecision.unknown,
        };
      } catch (_) {
        // Accuracy authorization can be unavailable; verify access again below.
      }
      if (!_valid(generation) || !_foreground) return;
      final stillAllowed = await gateway.checkPermission();
      if (!_valid(generation) || !_foreground) return;
      if (!_allowed(stillAllowed)) {
        _publish(LocationViewStatus.deniedOrRestricted);
        return;
      }
      _phase = _Phase.acquiring;
      if (continuous) {
        _listenForUpdates(generation, precision);
        return;
      }
      try {
        final position = await _oneFix();
        if (!_valid(generation) || !_foreground) return;
        final fix = _fix(position, precision);
        if (fix == null) throw StateError('Invalid location');
        final age = _now().toUtc().difference(fix.capturedAt);
        _publish(
          age >= freshness
              ? LocationViewStatus.stale
              : LocationViewStatus.fresh,
          fix,
        );
      } catch (error) {
        if (!_valid(generation) || !_foreground || error is _Cancelled) return;
        final timedOut = error is TimeoutException;
        // Never use a cached location after permission has been withdrawn.
        final allowed = _allowed(await gateway.checkPermission());
        if (!_valid(generation) || !_foreground) return;
        if (!allowed) {
          _publish(LocationViewStatus.deniedOrRestricted);
          return;
        }
        try {
          final last = await gateway.lastKnown().timeout(
            const Duration(seconds: 2),
          );
          if (!_valid(generation) || !_foreground) return;
          final fix = last == null ? null : _fix(last, precision);
          if (fix != null) {
            _publish(LocationViewStatus.lastKnown, fix);
            return;
          }
        } catch (_) {
          /* No cached fix is available. */
        }
        if (_valid(generation) && _foreground) {
          _publish(
            timedOut
                ? LocationViewStatus.timedOut
                : LocationViewStatus.unavailable,
          );
        }
      }
    } catch (_) {
      if (_valid(generation) && _foreground) {
        _publish(LocationViewStatus.unavailable);
      }
    } finally {
      if (_valid(generation)) {
        _busy = false;
        if (continuous && _subscription == null) {
          _end(state.status);
        } else if (!continuous) {
          _phase = _Phase.idle;
        }
      }
    }
  }

  void _listenForUpdates(int generation, LocationPrecision precision) {
    var checkingAccess = false;
    Future<void> checkAccess({bool failed = false}) async {
      if (!_valid(generation)) return;
      if (failed) {
        // Drop the fix and stop collecting before diagnosing a stream failure.
        _end(LocationViewStatus.unavailable);
      } else if (checkingAccess) {
        return;
      }
      final current = _generation;
      checkingAccess = true;
      try {
        final enabled = await gateway.servicesEnabled();
        if (!_valid(current)) return;
        if (!enabled) {
          _end(LocationViewStatus.servicesDisabled);
          return;
        }
        final permission = await gateway.checkPermission();
        if (!_valid(current)) return;
        if (!_allowed(permission)) {
          _end(LocationViewStatus.deniedOrRestricted);
        } else if (!failed) {
          notifyListeners(); // Refresh the displayed age even without new fixes.
        }
      } catch (_) {
        if (_valid(current)) _end(LocationViewStatus.unavailable);
      } finally {
        checkingAccess = false;
      }
    }

    _firstFixTimer = Timer(timeout, () {
      if (_valid(generation)) _end(LocationViewStatus.timedOut);
    });
    _watchdog = Timer.periodic(updateTarget, (_) => unawaited(checkAccess()));
    _subscription = gateway.positions().listen(
      (position) {
        if (!_valid(generation) || !_foreground) return;
        final fix = _fix(position, precision);
        if (fix == null) return;
        final previous = state.fix;
        final stale = _now().toUtc().difference(fix.capturedAt) >= freshness;
        if (previous != null) {
          // Sampling is best effort. Never replay a fix or stamp it as newer.
          final delta = fix.capturedAt.difference(previous.capturedAt);
          if (delta <= Duration.zero) return;
          if (delta < updateTarget &&
              !(state.status == LocationViewStatus.stale && !stale)) {
            return;
          }
        }
        _firstFixTimer?.cancel();
        _firstFixTimer = null;
        _publish(
          stale ? LocationViewStatus.stale : LocationViewStatus.fresh,
          fix,
        );
      },
      onError: (Object _) => unawaited(checkAccess(failed: true)),
      onDone: () => unawaited(checkAccess(failed: true)),
    );
  }

  Future<void> openSettings({required bool services}) async {
    try {
      if (services) {
        await gateway.openLocationSettings();
      } else {
        await gateway.openAppSettings();
      }
    } catch (_) {
      if (!_disposed) _publish(LocationViewStatus.unavailable);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final locationGatewayProvider = Provider<LocationGateway>(
  (ref) => GeolocatorGateway(),
);
final locationControllerProvider = Provider.autoDispose<LocationController>((
  ref,
) {
  final controller = LocationController(ref.watch(locationGatewayProvider));
  ref.listen(authSessionProvider, (_, next) {
    if (next.hasError || (next.hasValue && next.value?.verified != true)) {
      controller.clear();
    }
  });
  ref.onDispose(controller.dispose);
  return controller;
});
