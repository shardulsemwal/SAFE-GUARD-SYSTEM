import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../auth/data/auth_repository.dart';

const locationTimeout = Duration(seconds: 10);
const locationFreshness = Duration(minutes: 2);

enum LocationViewStatus {
  idle,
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
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }
  final LocationGateway gateway;
  final Duration timeout, freshness;
  final DateTime Function() _now;
  LocationViewState state = const LocationViewState(LocationViewStatus.idle);
  bool _foreground = true, _disposed = false, _busy = false;
  bool _monitoringOwnsGps = false;
  bool get monitoringOwnsGps => _monitoringOwnsGps;
  bool claimForMonitoring() {
    if (_disposed || _busy || _monitoringOwnsGps || !_foreground) return false;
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
  Timer? _staleTimer;

  bool _valid(int generation) => !_disposed && generation == _generation;
  void _publish(LocationViewStatus status, [LocationFix? fix]) {
    if (_disposed) return;
    _staleTimer?.cancel();
    state = LocationViewState(status, fix);
    notifyListeners();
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
      if (_phase != _Phase.permission) clear();
    }
  }

  Future<bool> _waitForForeground(int generation) async {
    if (!_foreground && _valid(generation)) {
      _resumed ??= Completer<void>();
      await _resumed!.future;
    }
    return _valid(generation) && _foreground;
  }

  void clear() {
    _generation++;
    _busy = false;
    _phase = _Phase.idle;
    final position = _position;
    if (position != null && !position.isCompleted) {
      position.completeError(_Cancelled());
    }
    final waiter = _resumed;
    _resumed = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
    _publish(LocationViewStatus.idle);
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
      if (identical(_subscription, sub)) _subscription = null;
      await sub.cancel();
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
        captured.isAfter(now.add(const Duration(seconds: 30)))) {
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

  Future<void> check() async {
    if (_busy || _disposed || !_foreground || _monitoringOwnsGps) return;
    final generation = ++_generation;
    _busy = true;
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
      try {
        final position = await _oneFix();
        if (!_valid(generation) || !_foreground) return;
        final fix = _fix(position, precision);
        if (fix == null) throw StateError('Invalid location');
        final age = _now().toUtc().difference(fix.capturedAt);
        _publish(
          age > freshness ? LocationViewStatus.stale : LocationViewStatus.fresh,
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
        _phase = _Phase.idle;
      }
    }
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
    _staleTimer?.cancel();
    _subscription?.cancel();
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
    if (next.hasValue && next.value == null) controller.clear();
  });
  ref.onDispose(controller.dispose);
  return controller;
});
