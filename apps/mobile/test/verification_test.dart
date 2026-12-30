import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeguard/app/safeguard_app.dart';
import 'package:safeguard/core/firebase/firebase_initialization_provider.dart';
import 'package:safeguard/features/auth/data/auth_repository.dart';
import 'package:safeguard/features/location/location_controller.dart';
import 'package:safeguard/features/monitoring/detection_engine.dart';
import 'package:safeguard/features/monitoring/monitoring_controller.dart';
import 'package:safeguard/features/verification/verification_controller.dart';
import 'package:safeguard/features/verification/verification_screen.dart';

import 'monitoring_test.dart' as fixtures;

class FakeFeedback implements VerificationFeedback {
  int starts = 0, stops = 0;
  @override
  Future<void> start() async {
    starts++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

PotentialAccidentEvent candidate(
  String id, [
  MonitoringMode mode = MonitoringMode.simulation,
]) => PotentialAccidentEvent(
  id: id,
  detectedAt: DateTime.utc(2026),
  mode: mode,
  gpsAvailable: false,
  speedDropObserved: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('action before deadline wins; at deadline expiry wins once', () {
    var now = Duration.zero;
    final feedback = FakeFeedback();
    final c = VerificationController(
      feedback: feedback,
      monotonicNow: () => now,
    );
    expect(c.begin(candidate('one')), isTrue);
    now = const Duration(milliseconds: 4999);
    c.choose(VerificationOutcome.safe);
    expect(c.result!.outcome, VerificationOutcome.safe);
    expect(c.result, isA<SyntheticVerificationResult>());
    expect(feedback.stops, 1);
    c.choose(VerificationOutcome.helpRequested);
    expect(feedback.stops, 1);
    c.dismiss();
    expect(c.begin(candidate('two', MonitoringMode.live)), isTrue);
    now += const Duration(seconds: 5);
    c.choose(VerificationOutcome.safe);
    expect(c.result!.outcome, VerificationOutcome.expired);
    expect(c.result, isA<LiveVerificationResult>());
    c.dispose();
  });

  test('custom deadline and help request produce a local result', () {
    var now = Duration.zero;
    final c = VerificationController(
      feedback: FakeFeedback(),
      duration: const Duration(seconds: 10),
      monotonicNow: () => now,
    );
    c.begin(candidate('help'));
    now = const Duration(seconds: 9);
    c.choose(VerificationOutcome.helpRequested);
    expect(c.result!.outcome, VerificationOutcome.helpRequested);
    expect(c.result!.mode, MonitoringMode.simulation);
    c.dispose();
  });

  test('timer refresh respects monotonic deadline, not tick count', () {
    var now = Duration.zero;
    final feedback = FakeFeedback();
    final c = VerificationController(
      feedback: feedback,
      monotonicNow: () => now,
    );
    c.begin(candidate('timer'));
    now = const Duration(milliseconds: 4999);
    c.refresh();
    expect(c.counting, isTrue);
    expect(c.secondsRemaining, 1);
    now = const Duration(seconds: 8);
    c.refresh();
    expect(c.result!.outcome, VerificationOutcome.expired);
    expect(feedback.stops, 1);
    c.dispose();
  });

  test('duplicate and overlapping events cannot create a second countdown', () {
    final feedback = FakeFeedback();
    final c = VerificationController(feedback: feedback);
    expect(c.begin(candidate('same')), isTrue);
    expect(c.begin(candidate('other')), isFalse);
    expect(c.begin(candidate('same')), isFalse);
    expect(feedback.starts, 1);
    c.choose(VerificationOutcome.safe);
    c.dismiss();
    expect(c.begin(candidate('same')), isFalse);
    expect(c.begin(candidate('new')), isTrue);
    c.dispose();
  });

  test('backgrounding interrupts and sign out clears result', () {
    final feedback = FakeFeedback();
    final c = VerificationController(feedback: feedback);
    c.begin(candidate('background'));
    c.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(c.result!.outcome, VerificationOutcome.interrupted);
    expect(feedback.stops, 1);
    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(c.result!.outcome, VerificationOutcome.interrupted);
    c.signOut();
    expect(c.visible, isFalse);
    c.dispose();
  });

  test('only eligible synthetic results reach the test queue sink', () async {
    var calls = 0;
    final saved = Completer<void>();
    final controller = VerificationController(
      feedback: FakeFeedback(),
      syntheticResultSink: (_) {
        calls++;
        return saved.future;
      },
    );
    controller.begin(candidate('safe'));
    controller.choose(VerificationOutcome.safe);
    expect(calls, 0);
    controller.dismiss();
    controller.begin(candidate('live', MonitoringMode.live));
    controller.choose(VerificationOutcome.helpRequested);
    expect(calls, 0);
    controller.dismiss();
    controller.begin(candidate('synthetic'));
    controller.choose(VerificationOutcome.helpRequested);
    expect(calls, 1);
    expect(controller.saveStatus, SyntheticSaveStatus.saving);
    saved.complete();
    await Future<void>.delayed(Duration.zero);
    expect(controller.saveStatus, SyntheticSaveStatus.saved);
    controller.dispose();
  });

  testWidgets(
    'verification remains usable on compact screens with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final controller = VerificationController(feedback: FakeFeedback());
      addTearDown(controller.dispose);
      controller.begin(candidate('compact'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationControllerProvider.overrideWith((ref) => controller),
          ],
          child: const MaterialApp(home: EmergencyVerificationScreen()),
        ),
      );
      expect(find.text('TEST — synthetic event'), findsOneWidget);
      expect(find.text("I'm Safe"), findsOneWidget);
      expect(find.text('I Need Help'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sign-out interrupts feedback and protects verification route', (
    tester,
  ) async {
    final feedback = FakeFeedback();
    final sessions = StreamController<AuthSession?>.broadcast();
    addTearDown(sessions.close);
    final container = ProviderContainer(
      overrides: [
        firebaseInitializationProvider.overrideWith((ref) async {}),
        authSessionProvider.overrideWith((ref) => sessions.stream),
        verificationFeedbackProvider.overrideWithValue(feedback),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SafeGuardApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    sessions.add(const AuthSession(email: 'test@example.test', verified: true));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/welcome');
    await tester.pumpAndSettle();
    container
        .read(verificationControllerProvider)
        .begin(candidate('signout', MonitoringMode.live));
    await tester.pump();
    expect(find.text('Possible incident detected'), findsOneWidget);
    sessions.add(null);
    await tester.pumpAndSettle();
    expect(container.read(verificationControllerProvider).visible, isFalse);
    expect(feedback.stops, 1);
    expect(find.text('Possible incident detected'), findsNothing);
  });

  testWidgets(
    'synthetic replay opens protected verification and returns home',
    (tester) async {
      final feedback = FakeFeedback();
      final motion = fixtures.FakeMotion();
      final container = ProviderContainer(
        overrides: [
          firebaseInitializationProvider.overrideWith((ref) async {}),
          authSessionProvider.overrideWith(
            (ref) => Stream.value(
              const AuthSession(email: 'test@example.test', verified: true),
            ),
          ),
          locationGatewayProvider.overrideWithValue(fixtures.NoLocation()),
          motionGatewayProvider.overrideWithValue(motion),
          verificationFeedbackProvider.overrideWithValue(feedback),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(motion.close);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SafeGuardApp(),
        ),
      );
      await tester.pumpAndSettle();
      container.read(routerProvider).go('/welcome');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Run synthetic simulation'),
        250,
      );
      await tester.ensureVisible(find.text('Run synthetic simulation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run synthetic simulation'));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.text('TEST — synthetic event'), findsOneWidget);
      expect(
        find.textContaining('No emergency alert will be sent'),
        findsOneWidget,
      );
      expect(find.text("I'm Safe"), findsOneWidget);
      expect(find.text('I Need Help'), findsOneWidget);
      expect(motion.accelerometer.hasListener, isFalse);
      await tester.tap(find.text("I'm Safe"));
      await tester.pump();
      expect(find.text('You marked yourself safe.'), findsOneWidget);
      expect(find.textContaining('Monitoring has stopped'), findsOneWidget);
      expect(
        container.read(verificationControllerProvider).result,
        isA<SyntheticVerificationResult>(),
      );
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Monitoring stopped'), 250);
      expect(find.text('Monitoring stopped'), findsOneWidget);
      expect(feedback.starts, 1);
      expect(feedback.stops, 1);
    },
  );
}
