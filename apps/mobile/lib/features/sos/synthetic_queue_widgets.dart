import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/data/auth_repository.dart';
import 'synthetic_journal.dart';
import 'synthetic_queue_engine.dart';

class SyntheticQueueBinding extends ConsumerStatefulWidget {
  const SyntheticQueueBinding({
    super.key,
    required this.engine,
    required this.child,
  });
  final SyntheticQueueEngine engine;
  final Widget child;
  @override
  ConsumerState<SyntheticQueueBinding> createState() =>
      _SyntheticQueueBindingState();
}

class _SyntheticQueueBindingState extends ConsumerState<SyntheticQueueBinding>
    with WidgetsBindingObserver {
  bool _foreground = true;
  void _resume() {
    if (_foreground) {
      unawaited(widget.engine.resume().catchError((Object _) {}));
    }
  }

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  @override
  void didUpdateWidget(covariant SyntheticQueueBinding oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      oldWidget.engine.interrupt();
      _resume();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _resume();
    } else {
      widget.engine.interrupt();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authSessionProvider, (_, next) {
      // Cancel an in-flight request on any identity transition; resume checks
      // the emulator UID against the journal owner before reading or sending.
      widget.engine.interrupt();
      if (next.hasValue && next.value != null) _resume();
    });
    return widget.child;
  }

  @override
  void dispose() {
    widget.engine.interrupt();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class SyntheticQueuePanel extends ConsumerStatefulWidget {
  const SyntheticQueuePanel({super.key});
  @override
  ConsumerState<SyntheticQueuePanel> createState() =>
      _SyntheticQueuePanelState();
}

class _SyntheticQueuePanelState extends ConsumerState<SyntheticQueuePanel> {
  Timer? _refresh;
  String? _message;
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  String _status(SyntheticQueueRecord entry) => switch (entry.status) {
    'queued' => 'Queued locally',
    'submitting' => 'Submitting test incident',
    'retryScheduled' => 'Retry scheduled',
    'retryNeeded' => 'Retry Needed',
    'blocked' => 'Action needed',
    'serverAccepted' => 'Test server accepted',
    'resolved' => 'Resolved in test',
    _ => 'Status unavailable',
  };
  Future<void> _action(Future<void> Function() action) async {
    try {
      await action();
      _message = null;
    } catch (_) {
      _message = 'Unable to update the test queue.';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(syntheticQueueEngineProvider);
    final identity = ref.watch(authSessionProvider);
    if (!kDebugMode || engine == null) {
      _refresh?.cancel();
      _refresh = null;
      return const SizedBox.shrink();
    }
    _refresh ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'TEST — synthetic incident queue',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text('No real emergency alerts are sent.'),
            if (_message != null) Text(_message!),
            if (engine.failureStatus != null)
              const Text(
                'Test queue unavailable. Pending entries have not been discarded.',
              ),
            FutureBuilder<List<SyntheticQueueRecord>>(
              key: ValueKey(identity.value),
              future: engine.visibleEntries(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text(
                    'Sign in to the test account to view this queue.',
                  );
                }
                if (!snapshot.hasData) return const Text('Loading test queue…');
                final entries = snapshot.data!;
                if (entries.isEmpty) {
                  return const Text('No synthetic incidents.');
                }
                return Column(
                  children: [
                    for (var index = 0; index < entries.length; index++)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Test incident ${index + 1}'),
                          Text(_status(entries[index])),
                          Wrap(
                            children: [
                              if (entries[index].status == 'retryNeeded' ||
                                  entries[index].status == 'blocked')
                                TextButton(
                                  onPressed: () => _action(
                                    () => engine.retryNow(
                                      entries[index].clientEventId,
                                    ),
                                  ),
                                  child: const Text('Retry'),
                                ),
                              if (entries[index].status != 'resolved')
                                TextButton(
                                  onPressed: () => _action(
                                    () => engine.requestResolution(
                                      entries[index].clientEventId,
                                    ),
                                  ),
                                  child: const Text('Resolve'),
                                ),
                            ],
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
