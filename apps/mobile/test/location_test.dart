import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/location/location_card.dart';
import 'package:safeguard/features/location/location_controller.dart';

final now = DateTime.utc(2026, 1, 1, 12);
Position sample({
  DateTime? timestamp,
  double lat = 1,
  bool hasAccuracy = true,
}) => Position(
  latitude: lat,
  longitude: 2,
  timestamp: timestamp ?? now,
  accuracy: 25,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  hasAccuracy: hasAccuracy,
);

class FakeGateway implements LocationGateway {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requested = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracyStatus = LocationAccuracyStatus.precise;
  Position? cached;
  Stream<Position> Function() stream = () => Stream.value(sample());
  Completer<LocationPermission>? prompt;
  int requests = 0, positionCalls = 0, lastCalls = 0;
  @override
  Future<bool> servicesEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    permission = prompt == null ? requested : await prompt!.future;
    return permission;
  }

  @override
  Future<LocationAccuracyStatus> accuracy() async => accuracyStatus;
  @override
  Stream<Position> positions() {
    positionCalls++;
    return stream();
  }

  @override
  Future<Position?> lastKnown() async {
    lastCalls++;
    return cached;
  }

  @override
  Future<bool> openAppSettings() async => true;
  @override
  Future<bool> openLocationSettings() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  LocationController controller(
    FakeGateway fake, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    final c = LocationController(fake, now: () => now, timeout: timeout);
    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    return c;
  }

  test('native positions require an actual timestamp', () {
    expect(
      () => GeolocatorGateway.positionFromNative({
        'latitude': 1.0,
        'longitude': 2.0,
      }),
      throwsStateError,
    );
    expect(
      () => GeolocatorGateway.positionFromNative({
        'latitude': 1.0,
        'longitude': 2.0,
        'timestamp': 0,
      }),
      throwsStateError,
    );
    expect(
      GeolocatorGateway.positionFromNative({
        'latitude': 1.0,
        'longitude': 2.0,
        'timestamp': now.millisecondsSinceEpoch,
      }).timestamp.toUtc(),
      now,
    );
  });
  testWidgets('last-known card displays age without coordinates', (
    tester,
  ) async {
    final fake = FakeGateway();
    final c = controller(fake);
    final old = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    c.state = LocationViewState(
      LocationViewStatus.lastKnown,
      LocationFix(
        latitude: 1,
        longitude: 2,
        accuracyMeters: 50,
        capturedAt: old,
        precision: LocationPrecision.approximate,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationControllerProvider.overrideWith((ref) {
            ref.onDispose(c.dispose);
            return c;
          }),
        ],
        child: const MaterialApp(home: Scaffold(body: LocationCard())),
      ),
    );
    expect(find.textContaining('3 hours old'), findsOneWidget);
    expect(
      find.textContaining('This is not a current location.'),
      findsOneWidget,
    );
    expect(find.textContaining('Approximate location access'), findsOneWidget);
  });
  test('denied and disabled states never retrieve a fix', () async {
    final fake = FakeGateway()..enabled = false;
    final c = controller(fake);
    await c.check();
    expect(c.state.status, LocationViewStatus.servicesDisabled);
    expect(fake.positionCalls, 0);
    fake.enabled = true;
    fake.permission = LocationPermission.denied;
    fake.requested = LocationPermission.deniedForever;
    await c.check();
    expect(c.state.status, LocationViewStatus.deniedOrRestricted);
    expect(fake.positionCalls, 0);
    expect(fake.lastCalls, 0);
    c.dispose();
  });
  test(
    'ordinary denial and unknown accuracy are not treated as precise',
    () async {
      final fake = FakeGateway()
        ..permission = LocationPermission.denied
        ..requested = LocationPermission.denied;
      final c = controller(fake);
      await c.check();
      expect(c.state.status, LocationViewStatus.denied);
      expect(fake.positionCalls, 0);
      fake.permission = LocationPermission.whileInUse;
      fake.accuracyStatus = LocationAccuracyStatus.unknown;
      await c.check();
      expect(c.state.fix!.precision, LocationPrecision.unknown);
      c.dispose();
    },
  );
  test('a timestamp too far in the future is not fresh', () async {
    final fake = FakeGateway()
      ..stream = () =>
          Stream.value(sample(timestamp: now.add(const Duration(minutes: 1))));
    final c = controller(fake);
    await c.check();
    expect(c.state.status, LocationViewStatus.unavailable);
    expect(c.state.fix, isNull);
    c.dispose();
  });
  test(
    'approximate, stale, unknown accuracy and invalid positions are honest',
    () async {
      final fake = FakeGateway()
        ..accuracyStatus = LocationAccuracyStatus.reduced;
      final c = controller(fake);
      await c.check();
      expect(c.state.status, LocationViewStatus.fresh);
      expect(c.state.fix!.precision, LocationPrecision.approximate);
      fake.stream = () => Stream.value(
        sample(
          timestamp: now.subtract(const Duration(minutes: 3)),
          hasAccuracy: false,
        ),
      );
      await c.check();
      expect(c.state.status, LocationViewStatus.stale);
      expect(c.state.fix!.accuracyMeters, isNull);
      fake.stream = () => Stream.value(sample(lat: 100));
      await c.check();
      expect(c.state.status, LocationViewStatus.unavailable);
      c.dispose();
    },
  );
  test('failed fix uses last known and labels it correctly', () async {
    final fake = FakeGateway()
      ..cached = sample(timestamp: now.subtract(const Duration(hours: 1)))
      ..stream = () => const Stream.empty();
    final c = controller(fake);
    await c.check();
    expect(c.state.status, LocationViewStatus.lastKnown);
    expect(c.state.fix!.capturedAt, now.subtract(const Duration(hours: 1)));
    c.dispose();
  });
  test('timeout cancels the location stream and reports unavailable', () async {
    var cancelled = false;
    final stream = StreamController<Position>(
      onCancel: () {
        cancelled = true;
      },
    );
    final fake = FakeGateway()..stream = () => stream.stream;
    final c = controller(fake, timeout: const Duration(milliseconds: 20));
    await c.check();
    expect(c.state.status, LocationViewStatus.timedOut);
    expect(cancelled, isTrue);
    c.dispose();
    await stream.close();
  });
  test(
    'permission dialog waits for resumed lifecycle before location access',
    () async {
      final fake = FakeGateway()
        ..permission = LocationPermission.denied
        ..prompt = Completer<LocationPermission>();
      final c = controller(fake);
      final task = c.check();
      await Future<void>.delayed(Duration.zero);
      c.didChangeAppLifecycleState(AppLifecycleState.inactive);
      c.didChangeAppLifecycleState(AppLifecycleState.paused);
      fake.prompt!.complete(LocationPermission.whileInUse);
      await Future<void>.delayed(Duration.zero);
      expect(fake.positionCalls, 0);
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await task;
      expect(c.state.status, LocationViewStatus.fresh);
      c.dispose();
    },
  );
  test('backgrounding cancels active subscription and clears data', () async {
    var cancelled = false;
    final stream = StreamController<Position>(
      onCancel: () {
        cancelled = true;
      },
    );
    final fake = FakeGateway()..stream = () => stream.stream;
    final c = controller(fake);
    final task = c.check();
    await Future<void>.delayed(Duration.zero);
    c.didChangeAppLifecycleState(AppLifecycleState.paused);
    await task;
    expect(cancelled, isTrue);
    expect(c.state.status, LocationViewStatus.idle);
    expect(c.state.fix, isNull);
    c.dispose();
    await stream.close();
  });
  testWidgets('card requires a tap and sign-out clears the result', (
    tester,
  ) async {
    final positions = StreamController<Position>.broadcast(sync: true);
    addTearDown(positions.close);
    final fake = FakeGateway()..stream = () => positions.stream;
    final sessions = StreamController<AuthSession?>();
    addTearDown(sessions.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationGatewayProvider.overrideWithValue(fake),
          authSessionProvider.overrideWith((ref) => sessions.stream),
        ],
        child: const MaterialApp(home: Scaffold(body: LocationCard())),
      ),
    );
    sessions.add(const AuthSession(email: 'test@example.test', verified: true));
    await tester.pump();
    expect(fake.positionCalls, 0);
    await tester.tap(find.text('Check location'));
    await tester.pump();
    expect(fake.positionCalls, 1);
    expect(positions.hasListener, isTrue);
    await tester.runAsync(() async {
      positions.add(sample(timestamp: DateTime.now().toUtc()));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(
      find.text('Location available'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((v) => v.data)
          .join(' | '),
    );
    sessions.add(null);
    await tester.pump();
    expect(find.text('Location not checked'), findsOneWidget);
  });
}
