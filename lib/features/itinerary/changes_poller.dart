import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Calls [onPoll] every [interval] while alive, and right away when the app comes back to the
/// foreground. Stops when disposed. Overlapping polls are skipped.
class ChangesPoller with WidgetsBindingObserver {
  ChangesPoller({required this.onPoll, this.interval = const Duration(seconds: 15)}) {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(interval, (_) => _run());
  }

  final Future<void> Function() onPoll;
  final Duration interval;
  late final Timer _timer;
  bool _running = false;
  bool _paused = false;

  Future<void> _run() async {
    if (_running || _paused) return;
    _running = true;
    try {
      await onPoll();
    } finally {
      _running = false;
    }
  }

  /// Polls now (pull to refresh).
  Future<void> pollNow() => _run();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) _run();
  }

  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
