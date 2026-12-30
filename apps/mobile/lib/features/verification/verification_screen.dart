import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../monitoring/detection_engine.dart';
import 'verification_controller.dart';

class EmergencyVerificationScreen extends ConsumerWidget {
  const EmergencyVerificationScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(verificationControllerProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final event = controller.event;
        if (event == null) return const SizedBox.shrink();
        final result = controller.result;
        final outcomeText = switch (result?.outcome) {
          VerificationOutcome.safe => 'You marked yourself safe.',
          VerificationOutcome.helpRequested =>
            'Help requested in this prototype.',
          VerificationOutcome.expired => 'The countdown ended.',
          VerificationOutcome.interrupted => 'Verification was interrupted.',
          null => 'Please respond if you can.',
        };
        return PopScope(
          canPop: false,
          child: Scaffold(
            backgroundColor: const Color(0xFFF5FAF8),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          Icons.health_and_safety_outlined,
                          size: 56,
                          color: const Color(0xFF00695C),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          event.mode == MonitoringMode.simulation
                              ? 'TEST — synthetic event'
                              : 'Possible incident detected',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF123B38),
                              ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Experimental verification. No emergency alert will be sent in this prototype.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            outcomeText,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (controller.counting) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            label:
                                '${controller.secondsRemaining} seconds remaining',
                            child: Text(
                              '${controller.secondsRemaining}',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.displayLarge
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFF9A3E24),
                                  ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: () =>
                                controller.choose(VerificationOutcome.safe),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                            ),
                            child: const Text("I'm Safe"),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => controller.choose(
                              VerificationOutcome.helpRequested,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                            ),
                            child: const Text('I Need Help'),
                          ),
                        ] else ...[
                          const SizedBox(height: 20),
                          if (controller.saveStatus ==
                              SyntheticSaveStatus.saving)
                            const Text(
                              'Saving synthetic test incident…',
                              textAlign: TextAlign.center,
                            ),
                          if (controller.saveStatus ==
                              SyntheticSaveStatus.saved)
                            const Text(
                              'Synthetic test incident saved locally.',
                              textAlign: TextAlign.center,
                            ),
                          if (controller.saveStatus ==
                              SyntheticSaveStatus.failed)
                            const Text(
                              'Could not save the synthetic test incident.',
                              textAlign: TextAlign.center,
                            ),
                          if (controller.saveStatus ==
                              SyntheticSaveStatus.failed)
                            TextButton(
                              onPressed: controller.retrySyntheticSave,
                              child: const Text('Retry saving'),
                            ),
                          const Text(
                            'No alert was sent. Monitoring has stopped; start it again from Home when you are ready.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed:
                                controller.saveStatus ==
                                    SyntheticSaveStatus.saving
                                ? null
                                : controller.dismiss,
                            child: const Text('Return to Home'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
