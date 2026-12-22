import 'package:flutter/foundation.dart';

import 'hover_target_entry.dart';
import 'pointer_session.dart';

/// Values of the last used pointer, for a debug view.
class HoverStats {
  const HoverStats({
    this.speed = 0,
    this.rate = 0,
    this.abruptStop = false,
    this.pressure = 0,
    this.stage = 0,
    this.kind = '-',
    this.signal = '-',
    this.targets = const [],
    this.captured,
  });

  /// In logical pixels for each second.
  final double speed;

  /// Pointer events in the last second.
  final int rate;
  final bool abruptStop;

  /// See `HoverState`.
  final double pressure;
  final int stage;
  final String kind;

  /// The last scroll or pan event.
  final String signal;

  /// The names of the targets that the pointer is on, the top one first.
  final List<String> targets;
  final String? captured;
}

/// Makes the values only while somebody listens.
class HoverStatsNotifier extends ValueNotifier<HoverStats> {
  HoverStatsNotifier() : super(const HoverStats());

  final List<double> _eventTimes = [];
  String signal = '-';

  bool get isWatched => hasListeners;

  /// There were events in the last second, so the rate still changes.
  bool isRecent(double now) =>
      _eventTimes.isNotEmpty && now - _eventTimes.last < 1.1;

  void addEvent(double time) {
    if (hasListeners) _eventTimes.add(time);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _eventTimes.clear();
    value = const HoverStats();
  }

  void update(PointerSession session, HoverTargetEntry? captured, double now) {
    if (!hasListeners) return;
    _eventTimes.removeWhere((time) => now - time > 1);
    value = HoverStats(
      speed: session.motion.speedAt(now),
      rate: _eventTimes.length,
      abruptStop: session.abruptStop,
      pressure: session.pressure,
      stage: session.stage,
      kind: session.kind.name,
      signal: signal,
      targets: [
        for (final contact in session.contacts.values)
          if (contact.isOn) contact.entry.debugName,
      ],
      captured: captured?.debugName,
    );
  }
}
