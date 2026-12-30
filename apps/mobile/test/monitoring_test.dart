import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/location/location_controller.dart';
import 'package:safeguard/features/monitoring/detection_engine.dart';
import 'package:safeguard/features/monitoring/monitoring_card.dart';
import 'package:safeguard/features/monitoring/monitoring_controller.dart';
import 'package:sensors_plus/sensors_plus.dart';

class NoLocation extends Fake implements LocationGateway {
  int checks = 0;
  @override
  Future<bool> servicesEnabled() async {
    checks++;
    return false;
  }
}

class FakeGps extends Fake implements LocationGateway {
  final updates = StreamController<Position>.broadcast(sync: true);
  @override
  Future<bool> servicesEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationAccuracyStatus> accuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Stream<Position> positions() => updates.stream;
}

Position gpsSample(double speed, DateTime time, {bool speedKnown = true}) =>
    Position(
      latitude: 1,
      longitude: 2,
      timestamp: time,
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 1,
      hasSpeed: speedKnown,
      hasSpeedAccuracy: true,
    );

class FakeMotion implements MotionGateway {
  final accelerometer = StreamController<UserAccelerometerEvent>.broadcast(
    sync: true,
  );
  final gyroscope = StreamController<GyroscopeEvent>.broadcast(sync: true);
  Duration? requested;
  @override
  Stream<UserAccelerometerEvent> acceleration(Duration samplingPeriod) {
    requested = samplingPeriod;
    return accelerometer.stream;
  }

  @override
  Stream<GyroscopeEvent> rotation(Duration samplingPeriod) => gyroscope.stream;
  Future<void> close() async {
    await accelerometer.close();
    await gyroscope.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('both fresh sensors must exceed thresholds within the window', () {
    final engine = DetectionEngine(const DetectionConfig());
    engine.acceleration(Duration.zero, 30, 0, 0);
    expect(engine.candidate(Duration.zero), isFalse);
    engine.rotation(const Duration(milliseconds: 100), 4, 0, 0);
    expect(engine.candidate(const Duration(milliseconds: 100)), isTrue);
    expect(engine.candidate(const Duration(milliseconds: 100)), isFalse);
  });

  test('rejects stale, invalid, out-of-order and missing readings', () {
    final engine = DetectionEngine(const DetectionConfig());
    engine.acceleration(Duration.zero, double.nan, 0, 0);
    engine.rotation(Duration.zero, 1e308, 1e308, 0);
    expect(engine.sensorsSeen, isFalse);
    engine.acceleration(const Duration(milliseconds: 10), 30, 0, 0);
    engine.rotation(const Duration(seconds: 3), 4, 0, 0);
    expect(engine.candidate(const Duration(seconds: 3)), isFalse);
    engine.acceleration(Duration.zero, 30, 0, 0);
    expect(engine.accelerationFresh(const Duration(seconds: 3)), isFalse);
    engine.invalidateRotation();
    expect(engine.sensorsFresh(const Duration(seconds: 3)), isFalse);
  });

  test('configurable windows and cooldown suppress repeated candidates', () {
    final engine = DetectionEngine(
      const DetectionConfig(
        window: Duration(milliseconds: 200),
        cooldown: Duration(seconds: 2),
      ),
    );
    engine.acceleration(Duration.zero, 30, 0, 0);
    engine.rotation(const Duration(milliseconds: 250), 4, 0, 0);
    expect(engine.candidate(const Duration(milliseconds: 250)), isFalse);
    engine.acceleration(const Duration(milliseconds: 300), 30, 0, 0);
    expect(engine.candidate(const Duration(milliseconds: 300)), isTrue);
    engine.acceleration(const Duration(milliseconds: 500), 30, 0, 0);
    engine.rotation(const Duration(milliseconds: 500), 4, 0, 0);
    expect(engine.candidate(const Duration(milliseconds: 500)), isFalse);
    engine.acceleration(const Duration(seconds: 3), 30, 0, 0);
    engine.rotation(const Duration(seconds: 3), 4, 0, 0);
    expect(engine.candidate(const Duration(seconds: 3)), isTrue);
  });

  test('speed is optional context and expires rather than implying zero', () {
    final engine = DetectionEngine(const DetectionConfig());
    expect(engine.speedDropNear(Duration.zero), isFalse);
    engine.speed(Duration.zero, 12);
    engine.speed(const Duration(seconds: 1), 5);
    expect(engine.speedDropNear(const Duration(seconds: 1)), isTrue);
    expect(engine.speedDropNear(const Duration(seconds: 7)), isFalse);
  });

  test('live streams request 50 Hz and backgrounding cancels both', () async {
    final motion = FakeMotion();
    final location = LocationController(NoLocation());
    final controller = MonitoringController(location, motion: motion);
    await controller.startLive();
    expect(motion.requested, const Duration(milliseconds: 20));
    motion.accelerometer.add(UserAccelerometerEvent(30, 0, 0, DateTime.now()));
    motion.gyroscope.add(GyroscopeEvent(4, 0, 0, DateTime.now()));
    expect(controller.status, MonitoringStatus.candidate);
    controller.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(controller.status, MonitoringStatus.stopped);
    expect(motion.accelerometer.hasListener, isFalse);
    expect(motion.gyroscope.hasListener, isFalse);
    controller.dispose();
    location.dispose();
    await motion.close();
  });

  test(
    'a sensor interruption stops monitoring and both subscriptions',
    () async {
      final motion = FakeMotion();
      final location = LocationController(NoLocation());
      final controller = MonitoringController(location, motion: motion);
      await controller.startLive();
      motion.accelerometer.addError(StateError('unavailable'));
      expect(controller.status, MonitoringStatus.interrupted);
      expect(motion.accelerometer.hasListener, isFalse);
      expect(motion.gyroscope.hasListener, isFalse);
      controller.dispose();
      location.dispose();
      await motion.close();
    },
  );

  test('delayed sensor samples do not get a new freshness window', () async {
    final motion = FakeMotion();
    final location = LocationController(NoLocation());
    final controller = MonitoringController(
      location,
      motion: motion,
      config: const DetectionConfig(
        sensorStaleAfter: Duration(milliseconds: 100),
      ),
    );
    await controller.startLive();
    motion.accelerometer.add(
      UserAccelerometerEvent(
        30,
        0,
        0,
        DateTime.now().subtract(const Duration(milliseconds: 90)),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    motion.gyroscope.add(GyroscopeEvent(4, 0, 0, DateTime.now()));
    expect(controller.event, isNull);
    expect(controller.accelerometerAvailable, isFalse);
    controller.dispose();
    location.dispose();
    await motion.close();
  });

  test(
    'GPS speed is optional, checked for validity and released on stop',
    () async {
      final motion = FakeMotion();
      final gps = FakeGps();
      final location = LocationController(gps);
      final controller = MonitoringController(location, motion: motion);
      await controller.startLive();
      expect(location.monitoringOwnsGps, isTrue);
      gps.updates.add(
        gpsSample(12, DateTime.now().subtract(const Duration(seconds: 1))),
      );
      gps.updates.add(gpsSample(5, DateTime.now()));
      expect(controller.gpsAvailable, isTrue);
      motion.accelerometer.add(
        UserAccelerometerEvent(30, 0, 0, DateTime.now()),
      );
      motion.gyroscope.add(GyroscopeEvent(4, 0, 0, DateTime.now()));
      expect(controller.event?.speedDropObserved, isTrue);
      gps.updates.add(gpsSample(0, DateTime.now(), speedKnown: false));
      expect(controller.gpsAvailable, isFalse);
      controller.stop();
      await Future<void>.delayed(Duration.zero);
      expect(location.monitoringOwnsGps, isFalse);
      expect(gps.updates.hasListener, isFalse);
      controller.dispose();
      location.dispose();
      await motion.close();
      await gps.updates.close();
    },
  );

  test('live monitoring and tracking cannot displace each other', () async {
    final motion = FakeMotion();
    final gps = FakeGps();
    final location = LocationController(gps);
    final controller = MonitoringController(location, motion: motion);
    final starting = controller.startLive();
    await location.startTracking();
    await starting;
    expect(controller.active, isTrue);
    expect(location.monitoringOwnsGps, isTrue);
    expect(location.tracking, isFalse);
    await location.startTracking();
    expect(gps.updates.hasListener, isTrue);
    expect(motion.accelerometer.hasListener, isTrue);
    expect(motion.gyroscope.hasListener, isTrue);
    controller.stop();
    await Future<void>.delayed(Duration.zero);
    await location.startTracking();
    expect(location.tracking, isTrue);
    await controller.startLive();
    expect(controller.active, isFalse);
    expect(gps.updates.hasListener, isTrue);
    controller.dispose();
    location.dispose();
    await motion.close();
    await gps.updates.close();
  });

  test(
    'monitoring without GPS still prevents a tracking permission prompt',
    () async {
      final motion = FakeMotion();
      final gateway = NoLocation();
      final location = LocationController(gateway);
      final controller = MonitoringController(location, motion: motion);
      await controller.startLive();
      expect(location.monitoringOwnsGps, isFalse);
      await location.startTracking();
      expect(gateway.checks, 1);
      expect(controller.active, isTrue);
      controller.dispose();
      expect(location.monitoringActive, isFalse);
      location.dispose();
      await motion.close();
    },
  );

  test('stopping synthetic replay cancels its pending candidate', () async {
    final motion = FakeMotion();
    final location = LocationController(NoLocation());
    final controller = MonitoringController(location, motion: motion);
    final replay = controller.runSimulation();
    controller.stop();
    await replay;
    expect(controller.event, isNull);
    expect(controller.status, MonitoringStatus.stopped);
    controller.dispose();
    location.dispose();
    await motion.close();
  });

  testWidgets('synthetic replay is labelled, local, and can be dismissed', (
    tester,
  ) async {
    final gateway = NoLocation();
    final motion = FakeMotion();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationGatewayProvider.overrideWithValue(gateway),
          motionGatewayProvider.overrideWithValue(motion),
          monitoringControllerProvider.overrideWith((ref) {
            final controller = MonitoringController(
              ref.watch(locationControllerProvider),
              motion: ref.watch(motionGatewayProvider),
            );
            ref.onDispose(controller.dispose);
            return controller;
          }),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.test', verified: true),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MonitoringCard())),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Run synthetic simulation'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('Mode: Synthetic simulation'), findsOneWidget);
    expect(
      find.text('Possible event detected — no alert sent'),
      findsOneWidget,
    );
    expect(find.text('Synthetic accelerometer: receiving'), findsOneWidget);
    expect(gateway.checks, 0);
    expect(motion.accelerometer.hasListener, isFalse);
    await tester.ensureVisible(find.text('Dismiss possible event'));
    await tester.tap(find.text('Dismiss possible event'));
    await tester.pump();
    expect(find.text('Monitoring stopped'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await motion.close();
  });

  testWidgets('sign-out stops monitoring and cancels subscriptions', (
    tester,
  ) async {
    final motion = FakeMotion();
    final sessions = StreamController<AuthSession?>.broadcast();
    addTearDown(sessions.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationGatewayProvider.overrideWithValue(NoLocation()),
          motionGatewayProvider.overrideWithValue(motion),
          authSessionProvider.overrideWith((ref) => sessions.stream),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MonitoringCard())),
        ),
      ),
    );
    sessions.add(const AuthSession(email: 'test@example.test', verified: true));
    await tester.pump();
    await tester.tap(find.text('Start monitoring'));
    await tester.pump();
    expect(motion.accelerometer.hasListener, isTrue);
    sessions.add(null);
    await tester.pump();
    expect(find.text('Monitoring stopped'), findsOneWidget);
    expect(motion.accelerometer.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox());
    await motion.close();
  });
}
