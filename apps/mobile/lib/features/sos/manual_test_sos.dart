import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'synthetic_journal.dart';
import 'synthetic_queue_engine.dart';

/// Only mounted on the isolated dashboard after emulator pairing.
class ManualTestSos extends StatefulWidget {
  const ManualTestSos({
    super.key,
    required this.engine,
    required this.entries,
    required this.busy,
    required this.onSaved,
  });

  final SyntheticQueueEngine engine;
  final List<SyntheticQueueRecord> entries;
  final bool busy;
  final Future<void> Function() onSaved;

  @override
  State<ManualTestSos> createState() => _ManualTestSosState();
}

class _ManualTestSosState extends State<ManualTestSos>
    with WidgetsBindingObserver {
  static const _duration = Duration(seconds: 2);
  Timer? _hold;
  int? _pointer;
  Offset _origin = Offset.zero;
  bool _saving = false;
  int _generation = 0;
  String? _notice;

  bool get _available =>
      kDebugMode &&
      !_saving &&
      !widget.busy &&
      !widget.entries.any((e) => e.isManual && e.status != 'resolved') &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(ManualTestSos oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_available || oldWidget.engine != widget.engine) _reset();
  }

  void _reset() {
    _generation++;
    _hold?.cancel();
    _hold = null;
    _pointer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _reset();
    setState(() {});
  }

  @override
  void dispose() {
    _reset();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _cancel(int pointer) {
    if (pointer == _pointer) setState(_reset);
  }

  Future<void> _activate() async {
    if (!mounted || !_available) return;
    setState(() {
      _reset();
      _saving = true;
      _notice = null;
    });
    try {
      await widget.engine.activateManualTest();
      if (!mounted) return;
      _notice = 'Test SOS saved on this device.';
      await widget.onSaved();
    } catch (_) {
      _notice =
          'Could not confirm test status. Refresh the queue before retrying.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // VoiceOver and switch users can confirm without a timed gesture.
  Future<void> _confirm() async {
    if (!_available) return;
    setState(_reset);
    final generation = _generation;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save a TEST SOS?'),
        content: const Text('No real contacts will be notified.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm TEST SOS'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true && generation == _generation) {
      await _activate();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();
    final open = widget.entries.any(
      (e) => e.isManual && e.status != 'resolved',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          enabled: _available,
          label: 'Manual TEST SOS',
          hint: 'Activate to open confirmation. No real alerts.',
          onTap: _available ? _confirm : null,
          excludeSemantics: true,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (!_available || _pointer != null) return;
              setState(() {
                _notice = null;
                _pointer = event.pointer;
                _origin = event.position;
                _hold = Timer(_duration, _activate);
              });
            },
            onPointerUp: (event) => _cancel(event.pointer),
            onPointerCancel: (event) => _cancel(event.pointer),
            onPointerMove: (event) {
              if ((event.position - _origin).distance > 16 ||
                  event.localPosition.dy < 0 ||
                  event.localPosition.dy >= 72) {
                _cancel(event.pointer);
              }
            },
            child: Container(
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _available
                    ? const Color(0xffa72328)
                    : const Color(0xff526c69),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _saving
                    ? 'Saving…'
                    : open
                    ? 'Manual TEST SOS pending or active'
                    : _hold != null
                    ? 'Release to cancel'
                    : 'Hold 2 seconds · TEST SOS',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        if (_hold != null)
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: _duration,
            builder: (_, value, child) => LinearProgressIndicator(value: value),
          ),
        if (_notice != null) Semantics(liveRegion: true, child: Text(_notice!)),
      ],
    );
  }
}

String testRequestStatus(SyntheticQueueRecord entry) {
  final state = switch (entry.status) {
    'queued' => 'Saved locally · awaiting test server',
    'submitting' => 'Submitting to test server',
    'retryScheduled' => 'Retry scheduled',
    'retryNeeded' => 'Retry needed',
    'blocked' => 'Action needed · check test pairing',
    'serverAccepted' => 'Accepted by test server · no real alerts',
    'resolved' => 'Resolved on test server',
    _ => 'Test status unavailable',
  };
  return entry.resolveRequested && entry.status != 'resolved'
      ? 'Resolution pending · $state'
      : state;
}
