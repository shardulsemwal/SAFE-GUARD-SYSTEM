import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'location_controller.dart';

class LocationCard extends ConsumerWidget {
  const LocationCard({super.key});

  String _message(LocationViewStatus status) => switch (status) {
    LocationViewStatus.idle => 'Location not checked',
    LocationViewStatus.stopped => 'Tracking stopped',
    LocationViewStatus.checking => 'Checking location…',
    LocationViewStatus.fresh => 'Location available',
    LocationViewStatus.stale => 'Location is stale',
    LocationViewStatus.lastKnown => 'Last known location',
    LocationViewStatus.servicesDisabled => 'Location services are turned off',
    LocationViewStatus.denied => 'Location permission was denied or restricted',
    LocationViewStatus.deniedOrRestricted =>
      'Location access is denied or restricted',
    LocationViewStatus.timedOut => 'Location check timed out',
    LocationViewStatus.unavailable => 'Location is unavailable',
  };

  String _time(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  String _age(DateTime value) {
    final age = DateTime.now().toUtc().difference(value.toUtc());
    if (age.isNegative) return 'Age unavailable';
    String unit(int value, String name) =>
        '$value $name${value == 1 ? '' : 's'} old';
    if (age.inMinutes < 1) return unit(age.inSeconds, 'second');
    if (age.inHours < 1) return unit(age.inMinutes, 'minute');
    if (age.inDays < 1) return unit(age.inHours, 'hour');
    return unit(age.inDays, 'day');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(locationControllerProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        final fix = state.fix;
        final tracking = controller.tracking;
        final checking = state.status == LocationViewStatus.checking;
        final busy =
            checking || controller.stopping || controller.monitoringOwnsGps;
        final precision = switch (fix?.precision) {
          LocationPrecision.approximate => 'Approximate location access',
          LocationPrecision.precise => 'Precise location access',
          _ => 'Location access accuracy unknown',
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
                  const Icon(
                    Icons.location_on_outlined,
                    color: Color(0xFF00695C),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Location',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: const Color(0xFF123B38),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  controller.monitoringOwnsGps
                      ? 'Location is in use by monitoring'
                      : tracking && checking
                      ? 'Waiting for location…'
                      : tracking && state.status == LocationViewStatus.fresh
                      ? 'Foreground tracking active'
                      : _message(state.status),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (fix != null) ...[
                const SizedBox(height: 6),
                Text(precision),
                Text(
                  fix.accuracyMeters == null
                      ? 'Estimated accuracy unavailable'
                      : 'Estimated accuracy: ${fix.accuracyMeters!.round()} m',
                ),
                Text('Captured: ${_time(fix.capturedAt)}'),
                if (tracking) Text(_age(fix.capturedAt)),
                if (state.status == LocationViewStatus.lastKnown)
                  Text(
                    '${_age(fix.capturedAt)} · This is not a current location.',
                  ),
              ],
              const SizedBox(height: 6),
              const Text('On this device only. Your location is not shared.'),
              if (controller.monitoringActive)
                const Text(
                  'Stop live monitoring before starting location tracking.',
                )
              else if (tracking)
                const Text(
                  'Leaving Home or locking your phone stops tracking.',
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: tracking
                    ? controller.stopTracking
                    : busy || controller.monitoringActive
                    ? null
                    : controller.startTracking,
                icon: Icon(
                  tracking
                      ? Icons.stop_circle_outlined
                      : Icons.play_arrow_rounded,
                ),
                label: Text(tracking ? 'Stop tracking' : 'Start tracking'),
              ),
              if (!tracking)
                OutlinedButton.icon(
                  onPressed: busy ? null : controller.check,
                  icon: checking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                  label: Text(
                    state.status == LocationViewStatus.idle ||
                            state.status == LocationViewStatus.stopped
                        ? 'Check location'
                        : checking
                        ? 'Checking…'
                        : 'Check again',
                  ),
                ),
              if (state.status == LocationViewStatus.servicesDisabled ||
                  state.status == LocationViewStatus.denied ||
                  state.status == LocationViewStatus.deniedOrRestricted)
                TextButton(
                  onPressed: () => controller.openSettings(
                    services:
                        state.status == LocationViewStatus.servicesDisabled,
                  ),
                  child: const Text('Open settings'),
                ),
            ],
          ),
        );
      },
    );
  }
}
