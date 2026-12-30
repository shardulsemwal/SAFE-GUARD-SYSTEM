import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'detection_engine.dart';
import 'monitoring_controller.dart';

class MonitoringCard extends ConsumerWidget {
  const MonitoringCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(monitoringControllerProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, controller.location]),
      builder: (context, _) {
        final mode = controller.mode;
        final status = switch (controller.status) {
          MonitoringStatus.stopped => 'Monitoring stopped',
          MonitoringStatus.starting => 'Checking sensor availability…',
          MonitoringStatus.active => 'Monitoring active',
          MonitoringStatus.degraded => 'Sensor data unavailable or stale',
          MonitoringStatus.candidate =>
            'Possible event detected — no alert sent',
          MonitoringStatus.interrupted =>
            'Monitoring stopped: sensor interrupted or unavailable',
        };
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFDCEAE7)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.sensors, color: Color(0xFF00695C)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Experimental monitoring',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF123B38),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Prototype only. It cannot send emergency alerts and has not been validated for accident detection.',
              ),
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  status,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (mode != null) ...[
                const SizedBox(height: 8),
                Text(
                  mode == MonitoringMode.live
                      ? 'Mode: Live sensors'
                      : 'Mode: Synthetic simulation',
                ),
                Text(
                  '${mode == MonitoringMode.simulation ? 'Synthetic accelerometer' : 'Accelerometer'}: ${controller.accelerometerAvailable ? 'receiving' : 'unavailable or stale'}',
                ),
                Text(
                  '${mode == MonitoringMode.simulation ? 'Synthetic gyroscope' : 'Gyroscope'}: ${controller.gyroscopeAvailable ? 'receiving' : 'unavailable or stale'}',
                ),
                Text(
                  'GPS speed: ${controller.gpsAvailable ? 'available' : 'unavailable'}',
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Monitoring stops when you leave Home or the app. GPS speed is used only if location access is already granted.',
              ),
              const SizedBox(height: 12),
              if (!controller.active) ...[
                if (controller.location.tracking)
                  const Text(
                    'Stop location tracking before starting live monitoring.',
                  ),
                FilledButton(
                  onPressed:
                      controller.location.tracking ||
                          controller.location.stopping
                      ? null
                      : controller.startLive,
                  child: const Text('Start monitoring'),
                ),
                if (kDebugMode)
                  OutlinedButton(
                    onPressed: controller.runSimulation,
                    child: const Text('Run synthetic simulation'),
                  ),
              ] else ...[
                if (controller.event != null)
                  TextButton(
                    onPressed: controller.dismiss,
                    child: const Text('Dismiss possible event'),
                  ),
                OutlinedButton(
                  onPressed: controller.stop,
                  child: const Text('Stop monitoring'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
