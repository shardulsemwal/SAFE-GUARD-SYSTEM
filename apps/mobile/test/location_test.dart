import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/location/location_card.dart';
import 'package:safeguard/features/location/location_controller.dart';
import 'package:safeguard/features/shell/presentation/dashboard_shell.dart';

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

  // Broadcast subscriptions can return a pre-completed Future from the real
  // zone. Let its cancellation callbacks run before advancing the fake clock.
  Future<void> drainCancellation(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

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

  testWidgets(
    'tracking samples by native time, expires without new data and recovers',
    (tester) async {
      var clock = now;
      final updates = StreamController<Position>.broadcast(sync: true);
      final fake = FakeGateway()
        ..accuracyStatus = LocationAccuracyStatus.reduced
        ..stream = () => updates.stream;
      final c = LocationController(
        fake,
        now: () => clock,
        updateTarget: const Duration(seconds: 3),
        freshness: const Duration(seconds: 8),
      )..didChangeAppLifecycleState(AppLifecycleState.resumed);
      await c.startTracking();
      await c.startTracking();
      await c.check();
      expect(fake.positionCalls, 1);
      expect(c.claimForMonitoring(), isFalse);
      updates.add(sample(timestamp: now.add(const Duration(seconds: 1))));
      updates.add(sample(lat: double.nan));
      expect(c.state.fix, isNull);
      updates.add(sample());
      expect(c.state.fix!.precision, LocationPrecision.approximate);
      expect(c.state.fix!.accuracyMeters, 25);
      clock = now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      updates.add(sample(timestamp: now.add(const Duration(seconds: 2))));
      expect(c.state.fix!.capturedAt, now);
      updates.add(sample(timestamp: clock, hasAccuracy: false));
      updates.add(sample());
      expect(c.state.fix!.capturedAt, clock);
      expect(c.state.fix!.accuracyMeters, isNull);
      clock = clock.add(const Duration(seconds: 8));
      await tester.pump(const Duration(seconds: 8));
      expect(c.state.status, LocationViewStatus.stale);
      updates.add(sample(timestamp: clock));
      expect(c.state.status, LocationViewStatus.fresh);
      c.stopTracking();
      await drainCancellation(tester);
      expect(c.state.fix, isNull);
      expect(updates.hasListener, isFalse);
      expect(c.claimForMonitoring(), isTrue);
      c.releaseFromMonitoring();
      c.dispose();
      addTearDown(updates.close);
    },
  );

  testWidgets(
    'no fixes, stream failure, revocation and disabled services stop tracking',
    (tester) async {
      final updates = StreamController<Position>.broadcast(sync: true);
      final fake = FakeGateway()..stream = () => updates.stream;
      final c = controller(fake);
      await c.startTracking();
      await tester.pump(locationTimeout);
      await drainCancellation(tester);
      expect(c.state.status, LocationViewStatus.timedOut);
      expect(updates.hasListener, isFalse);
      expect(fake.lastCalls, 0);
      await c.startTracking();
      updates.add(sample());
      updates.addError(StateError('unavailable'));
      await drainCancellation(tester);
      expect(c.tracking, isFalse);
      expect(c.state.status, LocationViewStatus.unavailable);
      expect(c.state.fix, isNull);
      await c.startTracking();
      updates.add(sample());
      fake.permission = LocationPermission.deniedForever;
      await tester.pump(locationUpdateTarget);
      await drainCancellation(tester);
      expect(c.state.status, LocationViewStatus.deniedOrRestricted);
      expect(c.tracking, isFalse);
      expect(c.state.fix, isNull);
      expect(fake.requests, 0);
      fake.permission = LocationPermission.whileInUse;
      await c.startTracking();
      updates.add(sample());
      fake.enabled = false;
      await tester.pump(locationUpdateTarget);
      await drainCancellation(tester);
      expect(c.state.status, LocationViewStatus.servicesDisabled);
      expect(updates.hasListener, isFalse);
      expect(c.state.fix, isNull);
      await c.startTracking();
      expect(c.tracking, isFalse);
      expect(fake.positionCalls, 4);
      c.dispose();
      addTearDown(updates.close);
    },
  );

  testWidgets(
    'only an inactive permission dialog may continue tracking on resume',
    (tester) async {
      final updates = StreamController<Position>.broadcast(sync: true);
      final fake = FakeGateway()
        ..permission = LocationPermission.denied
        ..prompt = Completer<LocationPermission>()
        ..stream = () => updates.stream;
      final c = controller(fake);
      final start = c.startTracking();
      await tester.pump();
      c.didChangeAppLifecycleState(AppLifecycleState.inactive);
      fake.prompt!.complete(LocationPermission.whileInUse);
      await tester.pump();
      expect(updates.hasListener, isFalse);
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await start;
      expect(updates.hasListener, isTrue);
      updates.add(sample());
      c.didChangeAppLifecycleState(AppLifecycleState.inactive);
      c.didChangeAppLifecycleState(AppLifecycleState.paused);
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await drainCancellation(tester);
      expect(updates.hasListener, isFalse);
      expect(c.state.status, LocationViewStatus.stopped);
      expect(c.state.fix, isNull);
      fake.permission = LocationPermission.denied;
      fake.prompt = Completer<LocationPermission>();
      final interrupted = c.startTracking();
      await tester.pump();
      c.didChangeAppLifecycleState(AppLifecycleState.hidden);
      fake.prompt!.complete(LocationPermission.whileInUse);
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await interrupted;
      expect(fake.positionCalls, 1);
      expect(c.tracking, isFalse);
      fake.permission = LocationPermission.denied;
      fake.prompt = null;
      fake.requested = LocationPermission.denied;
      await c.startTracking();
      expect(c.state.status, LocationViewStatus.denied);
      expect(c.tracking, isFalse);
      expect(updates.hasListener, isFalse);
      c.dispose();
      addTearDown(updates.close);
    },
  );

  test('stop drains the native listener before restart and disposal clears the fix', () async {
    final drained = Completer<void>();
    final first = StreamController<Position>(onCancel: () => drained.future);
    final next = StreamController<Position>.broadcast(sync: true);
    final fake = FakeGateway()..stream = () => first.stream;
    final c = controller(fake);
    await c.startTracking();
    first.add(sample());
    c.stopTracking();
    fake.stream = () => next.stream;
    await c.startTracking();
    await c.check();
    expect(c.claimForMonitoring(), isFalse);
    expect(fake.positionCalls, 1);
    drained.complete();
    await Future<void>.delayed(Duration.zero);
    expect(c.state.fix, isNull);
    await c.startTracking();
    next.add(sample());
    expect(c.state.fix, isNotNull);
    c.dispose();
    expect(c.state.fix, isNull);
    expect(next.hasListener, isFalse);
    await first.close();
    await next.close();
  });

  testWidgets(
    'Start and Stop are explicit, sign-out clears active tracking and never shows coordinates',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final updates = StreamController<Position>.broadcast(sync: true);
      final fake = FakeGateway()..stream = () => updates.stream;
      final sessions = StreamController<AuthSession?>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            locationGatewayProvider.overrideWithValue(fake),
            authSessionProvider.overrideWith((ref) => sessions.stream),
          ],
          child: const MaterialApp(home: Scaffold(body: LocationCard())),
        ),
      );
      sessions.add(const AuthSession(email: '', verified: true));
      await tester.pump();
      expect(fake.positionCalls, 0);
      await tester.tap(find.text('Start tracking'));
      await tester.pump();
      updates.add(sample(lat: 12.345678, timestamp: DateTime.now().toUtc()));
      await tester.pump();
      expect(find.text('Foreground tracking active'), findsOneWidget);
      expect(find.textContaining('12.345678'), findsNothing);
      expect(find.textContaining('Captured:'), findsOneWidget);
      await tester.tap(find.text('Stop tracking'));
      await drainCancellation(tester);
      expect(find.text('Tracking stopped'), findsOneWidget);
      expect(updates.hasListener, isFalse);
      await tester.tap(find.text('Start tracking'));
      await tester.pump();
      updates.add(sample(timestamp: DateTime.now().toUtc()));
      expect(updates.hasListener, isTrue);
      sessions.add(null);
      await tester.pump();
      expect(find.textContaining('Captured:'), findsNothing);
      expect(updates.hasListener, isFalse);
      expect(find.text('Check location'), findsOneWidget);
      addTearDown(updates.close);
      addTearDown(sessions.close);
    },
  );
  testWidgets('scrolling Home keeps the session but leaving Home cancels it', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final updates = StreamController<Position>.broadcast(sync: true);
    addTearDown(updates.close);
    final fake = FakeGateway()..stream = () => updates.stream;
    final home = ValueNotifier(true);
    addTearDown(home.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationGatewayProvider.overrideWithValue(fake),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(const AuthSession(email: '', verified: true)),
          ),
        ],
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: home,
            builder: (_, visible, _) =>
                visible ? const DashboardHome() : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Start tracking'), 180);
    await Scrollable.ensureVisible(
      tester.element(find.text('Start tracking')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start tracking').hitTestable());
    await tester.pumpAndSettle();
    expect(updates.hasListener, isTrue);
    await tester.scrollUntilVisible(find.text('Start monitoring'), 180);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start monitoring'),
          )
          .onPressed,
      isNull,
    );
    expect(updates.hasListener, isTrue);
    home.value = false;
    await tester.pumpAndSettle();
    expect(updates.hasListener, isFalse);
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
