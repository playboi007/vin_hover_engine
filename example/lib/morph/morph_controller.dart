import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'morph_painters.dart';

enum MorphPhase { idle, capturing, morphing, revealed, linked, unmorphing }

/// A chain of effects: rest, change into the back side, fill a ring, follow the
/// pointer, drop.
///
/// The hover engine decides when each step starts. This class only reacts to
/// its events. [MorphSurface] draws it.
class MorphController extends ChangeNotifier {
  MorphController({
    required TickerProvider vsync,
    this.config = const MorphConfig(),
  }) {
    morph = AnimationController(vsync: vsync, duration: config.morphTime)
      ..addStatusListener(_onMorphStatus);
    hover.events.listen(_onHover);
  }

  final MorphConfig config;
  final HoverController hover = HoverController();

  late final List<HoverRecognizer> recognizers = [
    Dwell(config.dwellTime),
    // The ring starts when the back side is visible.
    Link(
      after: Dwell,
      delay: config.morphTime + config.linkDelay,
      time: config.linkTime,
    ),
  ];

  /// Set by the surface. Returns snapshots of the front and back widgets.
  Future<MorphSnapshot?> Function()? snapshotProvider;

  /// From the front widget (0) to the back widget (1).
  late final AnimationController morph;

  MorphPhase get phase => _phase;
  MorphPhase _phase = MorphPhase.idle;

  /// All phase changes, oldest first. The self-test reads it.
  final List<MorphPhase> history = [MorphPhase.idle];

  MorphSnapshot? snapshot;
  final List<MorphDrop> drops = [];

  /// Where the morph started, in the coordinates of the card.
  Offset origin = Offset.zero;

  /// The point of the card that the pointer holds.
  Offset grab = Offset.zero;

  bool _disposed = false;

  void _setPhase(MorphPhase phase) {
    if (_disposed || _phase == phase) return;
    _phase = phase;
    history.add(phase);
    if (history.length > 200) history.removeAt(0);
    notifyListeners();
  }

  // ── Actions ────────────────────────────────────────────────

  /// Starts the chain at once. No rest is necessary.
  void start() => hover.start<Dwell>();

  /// Stops the chain. The pointer must move before the next one.
  void stop() => hover.stop();

  void clearDrops() {
    _disposeLater([for (final drop in drops) drop.image]);
    drops.clear();
    notifyListeners();
  }

  // ── Events ─────────────────────────────────────────────────

  void _onHover(HoverEvent event) {
    switch (event) {
      case DwellStarted():
        _showBack(event.local);
      case LinkStarted() when snapshot != null:
        grab = event.local;
        morph.value = 1;
        _setPhase(MorphPhase.linked);
      case LinkStarted():
        hover.stop(); // The snapshot took too long.
      case LinkEnded(isDrop: true):
        _drop(event.global);
      case DwellEnded(reason: != HoverEnd.replaced) || LinkEnded():
        _showFront();
    }
  }

  void _onMorphStatus(AnimationStatus status) {
    if (status.isCompleted && _phase == MorphPhase.morphing) {
      _setPhase(MorphPhase.revealed);
    } else if (status.isDismissed && _phase == MorphPhase.unmorphing) {
      _setPhase(MorphPhase.idle);
    }
  }

  Future<void> _showBack(Offset local) async {
    if (_phase == MorphPhase.idle) {
      _setPhase(MorphPhase.capturing);
      final snap = await snapshotProvider?.call();
      if (_disposed || _phase != MorphPhase.capturing || snap == null) {
        snap?.dispose();
        if (_phase == MorphPhase.capturing) _setPhase(MorphPhase.idle);
        return;
      }
      if (snapshot case final old?) _disposeLater([old.front, old.back]);
      snapshot = snap;
      origin = local;
    }
    _setPhase(MorphPhase.morphing);
    morph.forward();
  }

  void _showFront() {
    if (_phase == MorphPhase.idle) return;
    if (_phase == MorphPhase.capturing) return _setPhase(MorphPhase.idle);
    _setPhase(MorphPhase.unmorphing);
    morph.reverse();
  }

  void _drop(Offset global) {
    final snap = snapshot!;
    drops.add(MorphDrop(snap.back.clone(), global - grab, snap.size));
    _setPhase(MorphPhase.idle);
    morph.value = 0;
  }

  void _disposeLater(List<ui.Image> images) =>
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final image in images) {
          image.dispose();
        }
      });

  @override
  void dispose() {
    _disposed = true;
    hover.dispose();
    morph.dispose();
    snapshot?.dispose();
    for (final drop in drops) {
      drop.image.dispose();
    }
    super.dispose();
  }
}
