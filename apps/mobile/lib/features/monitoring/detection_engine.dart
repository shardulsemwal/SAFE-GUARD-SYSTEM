import 'dart:math';

enum MonitoringMode { live, simulation }

class DetectionConfig {
  const DetectionConfig({
    this.samplingPeriod = const Duration(milliseconds: 20),
    this.accelerationThreshold = 25,
    this.rotationThreshold = 3,
    this.filterAlpha = 0.35,
    this.speedDropThreshold = 4,
    this.maxSpeedAccuracy = 3,
    this.window = const Duration(milliseconds: 700),
    this.sensorStaleAfter = const Duration(seconds: 2),
    this.gpsStaleAfter = const Duration(seconds: 5),
    this.cooldown = const Duration(seconds: 15),
  });
  final Duration samplingPeriod,
      window,
      sensorStaleAfter,
      gpsStaleAfter,
      cooldown;
  final double accelerationThreshold,
      rotationThreshold,
      filterAlpha,
      speedDropThreshold,
      maxSpeedAccuracy;
}

class PotentialAccidentEvent {
  const PotentialAccidentEvent({
    required this.id,
    required this.detectedAt,
    required this.mode,
    required this.gpsAvailable,
    required this.speedDropObserved,
    this.configVersion = 'prototype-v1',
  });
  final String id;
  final DateTime detectedAt;
  final MonitoringMode mode;
  final bool gpsAvailable;
  final bool speedDropObserved;
  final String configVersion;
}

class DetectionEngine {
  DetectionEngine(this.config);
  final DetectionConfig config;
  Duration? _accelAt,
      _gyroAt,
      _accelPeakAt,
      _gyroPeakAt,
      _lastCandidate,
      _speedAt,
      _speedDropAt;
  double _filteredAcceleration = 0, _filteredRotation = 0;
  double? _previousSpeed;
  bool get sensorsSeen => _accelAt != null && _gyroAt != null;
  bool accelerationFresh(Duration now) =>
      _accelAt != null &&
      now >= _accelAt! &&
      now - _accelAt! <= config.sensorStaleAfter;
  bool rotationFresh(Duration now) =>
      _gyroAt != null &&
      now >= _gyroAt! &&
      now - _gyroAt! <= config.sensorStaleAfter;
  bool sensorsFresh(Duration now) =>
      accelerationFresh(now) && rotationFresh(now);
  void invalidateAcceleration() {
    _accelAt = null;
    _accelPeakAt = null;
  }

  void invalidateRotation() {
    _gyroAt = null;
    _gyroPeakAt = null;
  }

  void speed(Duration at, double value) {
    if (!value.isFinite || value < 0 || (_speedAt != null && at <= _speedAt!)) {
      return;
    }
    if (_speedAt != null &&
        at - _speedAt! <= config.gpsStaleAfter &&
        _previousSpeed! - value >= config.speedDropThreshold) {
      _speedDropAt = at;
    }
    _previousSpeed = value;
    _speedAt = at;
  }

  bool speedDropNear(Duration now) =>
      _speedDropAt != null &&
      now >= _speedDropAt! &&
      now - _speedDropAt! <= config.gpsStaleAfter;
  void acceleration(Duration at, double x, double y, double z) {
    if (!x.isFinite ||
        !y.isFinite ||
        !z.isFinite ||
        (_accelAt != null && at <= _accelAt!)) {
      return;
    }
    final magnitude = sqrt(x * x + y * y + z * z);
    if (!magnitude.isFinite) return;
    _accelAt = at;
    _filteredAcceleration =
        config.filterAlpha * magnitude +
        (1 - config.filterAlpha) * _filteredAcceleration;
    // Preserve abrupt peaks; filtered magnitude is available for tuning.
    if (magnitude >= config.accelerationThreshold ||
        _filteredAcceleration >= config.accelerationThreshold) {
      _accelPeakAt = at;
    }
  }

  void rotation(Duration at, double x, double y, double z) {
    if (!x.isFinite ||
        !y.isFinite ||
        !z.isFinite ||
        (_gyroAt != null && at <= _gyroAt!)) {
      return;
    }
    final magnitude = sqrt(x * x + y * y + z * z);
    if (!magnitude.isFinite) return;
    _gyroAt = at;
    _filteredRotation =
        config.filterAlpha * magnitude +
        (1 - config.filterAlpha) * _filteredRotation;
    if (magnitude >= config.rotationThreshold ||
        _filteredRotation >= config.rotationThreshold) {
      _gyroPeakAt = at;
    }
  }

  bool candidate(Duration now) {
    if (!sensorsFresh(now) || _accelPeakAt == null || _gyroPeakAt == null) {
      return false;
    }
    if ((now - _accelPeakAt!) > config.window ||
        (now - _gyroPeakAt!) > config.window) {
      return false;
    }
    if (_lastCandidate != null && now - _lastCandidate! < config.cooldown) {
      return false;
    }
    _lastCandidate = now;
    _accelPeakAt = null;
    _gyroPeakAt = null;
    return true;
  }
}
