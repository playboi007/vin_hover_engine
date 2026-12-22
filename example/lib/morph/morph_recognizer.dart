import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'morph_painters.dart';

enum MorphPhase { idle, capturing, morphing, revealed, linked, unmorphing }

/// Dwell → morph → link ring → linked (pointer capture) → drop.
///
/// The recognizer has no widget code. [MorphSurface] gives it snapshots and
/// draws its state.
class MorphRecognizer extends HoverRecognizer with ChangeNotifier {
  MorphRecognizer({this.config = const MorphConfig()});

  final MorphConfig config;

  /// Set by the surface. Returns snapshots of the front and back widgets.
  Future<MorphSnapshot?> Function()? snapshotProvider;

  HoverEngine get _engine => HoverEngine.instance;

  MorphPhase get phase => _phase;
  MorphPhase _phase = MorphPhase.idle;

  /// All phase changes, oldest first. The self-test reads it.
  final List<MorphPhase> history = [MorphPhase.idle];

  double morph = 0;
  double link = 0;
  double speed = 0;
  Offset origin = Offset.zero;
  Offset local = Offset.zero;
  Offset grab = Offset.zero;
  Offset linkGlobal = Offset.zero;

  /// True when the link button started the sequence. Then the sequence does
  /// not need a dwell, and it continues when the pointer leaves.
  bool manual = false;

  MorphSnapshot? snapshot;
  final List<MorphDrop> drops = [];

  bool _inside = false;
  bool _covered = false;
  double _lastTick = -1;
  double _revealT = 0;
  double _disarmT = -1;
  int _token = 0;
  bool _disposed = false;

  @override
  bool get wantsTicks => _phase != MorphPhase.idle || _inside;

  void _setPhase(MorphPhase p) {
    if (_phase == p) return;
    _phase = p;
    history.add(p);
    if (history.length > 200) history.removeAt(0);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ── Actions ────────────────────────────────────────────────

  /// Starts the full sequence: morph, ring, link. No dwell is necessary.
  void startLink() {
    manual = true;
    switch (_phase) {
      case MorphPhase.idle:
        _beginCapture();
      case MorphPhase.unmorphing:
        _setPhase(MorphPhase.morphing);
      case MorphPhase.revealed:
        _revealT = _engine.now;
      case MorphPhase.capturing || MorphPhase.morphing || MorphPhase.linked:
        break;
    }
    _engine.requestTicks();
    _notify();
  }

  /// Stops the sequence and goes back to the front widget. The pointer must
  /// move before the next dwell.
  void unlink() {
    manual = false;
    link = 0;
    _disarmT = _engine.now;
    switch (_phase) {
      case MorphPhase.capturing:
        _token++;
        _setPhase(MorphPhase.idle);
      case MorphPhase.morphing || MorphPhase.revealed:
        _setPhase(MorphPhase.unmorphing);
      case MorphPhase.linked:
        _setPhase(MorphPhase.unmorphing);
        morph = 1;
        if (entry != null) _engine.release(entry!);
      case MorphPhase.idle || MorphPhase.unmorphing:
        break;
    }
    _engine.requestTicks();
    _notify();
  }

  /// Goes to idle at once.
  void reset() {
    _token++;
    manual = false;
    morph = 0;
    link = 0;
    _setPhase(MorphPhase.idle);
    if (entry != null) _engine.release(entry!);
    _notify();
  }

  void clearDrops() {
    final old = [for (final d in drops) d.image];
    drops.clear();
    _disposeLater(old);
    _notify();
  }

  // ── Engine callbacks ───────────────────────────────────────

  @override
  void onEnter(HoverContext c) {
    _inside = true;
    local = c.local;
    _engine.requestTicks();
  }

  @override
  void onExit(HoverContext c) {
    _inside = false;
    if (!manual &&
        (_phase == MorphPhase.morphing || _phase == MorphPhase.revealed)) {
      link = 0;
      _setPhase(MorphPhase.unmorphing);
    }
    _notify();
  }

  @override
  void onSample(HoverContext c) {
    local = c.local;
    _covered = c.covered;
    speed = c.speed;
    if (_phase == MorphPhase.linked) linkGlobal = c.global;
    _notify();
  }

  @override
  void onButton(PointerEvent event, HoverContext c) {
    if (_phase == MorphPhase.linked && event is PointerUpEvent) _drop();
  }

  /// For example the Escape key.
  @override
  void onCaptureEnd(HoverCaptureEnd reason, HoverContext c) {
    if (reason != HoverCaptureEnd.released) unlink();
  }

  @override
  void onTick(HoverContext c) {
    final now = c.now;
    final dt = _lastTick < 0 ? 0.0 : (now - _lastTick).clamp(0.0, 0.05);
    _lastTick = now;
    _inside = c.inside;
    _covered = c.covered;
    speed = c.speed;
    local = c.local;

    final armed = c.stillSince > _disarmT;
    final dwell =
        config.dwellTime * (c.abruptStop ? config.abruptStopFactor : 1);
    final dwellDone = _inside && !_covered && armed && c.stillFor >= dwell;

    switch (_phase) {
      case MorphPhase.idle:
        if (dwellDone) _beginCapture();
      case MorphPhase.capturing || MorphPhase.linked:
        break;
      case MorphPhase.morphing:
        morph = math.min(1.0, morph + dt / config.morphTime);
        if (morph >= 1) {
          _setPhase(MorphPhase.revealed);
          _revealT = now;
        }
      case MorphPhase.revealed:
        if (!manual && (_covered || !armed)) {
          link = 0;
          break;
        }
        final start = manual ? _revealT : math.max(c.stillSince, _revealT);
        link = ((now - start - config.linkDelay) / config.linkTime).clamp(
          0.0,
          1.0,
        );
        if (link >= 1) _beginLink(c);
      case MorphPhase.unmorphing:
        morph = math.max(0.0, morph - dt / config.morphTime);
        if (morph <= 0) {
          manual = false;
          _setPhase(MorphPhase.idle);
        } else if (dwellDone) {
          _setPhase(MorphPhase.morphing);
        }
    }
    _notify();
  }

  // ── Steps ──────────────────────────────────────────────────

  Future<void> _beginCapture() async {
    final provider = snapshotProvider;
    if (provider == null) return;
    _setPhase(MorphPhase.capturing);
    final token = ++_token;
    _notify();

    MorphSnapshot? snap;
    try {
      snap = await provider();
    } catch (err) {
      debugPrint('Snapshot failed: $err');
    }
    if (_disposed || token != _token) {
      snap?.dispose();
      return;
    }
    if (snap == null || (!manual && !_inside)) {
      snap?.dispose();
      _setPhase(MorphPhase.idle);
      _notify();
      return;
    }
    final old = snapshot;
    snapshot = snap;
    if (old != null) _disposeLater([old.front, old.back]);
    origin = local;
    morph = 0;
    _setPhase(MorphPhase.morphing);
    _engine.requestTicks();
    _notify();
  }

  void _beginLink(HoverContext c) {
    link = 0;
    grab = local;
    linkGlobal = c.global;
    _setPhase(MorphPhase.linked);
    if (entry != null) {
      _engine.capture(entry!, cursor: SystemMouseCursors.grabbing);
    }
  }

  void _drop() {
    final snap = snapshot;
    if (snap != null) {
      drops.add(MorphDrop(snap.back.clone(), linkGlobal - grab, snap.size));
    }
    morph = 0;
    link = 0;
    manual = false;
    _disarmT = _engine.now;
    _setPhase(MorphPhase.idle);
    if (entry != null) _engine.release(entry!);
    _notify();
  }

  void _disposeLater(List<ui.Image> images) {
    if (images.isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      for (final img in images) {
        img.dispose();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    if (entry != null && _engine.captured == entry) _engine.release(entry!);
    snapshot?.dispose();
    for (final d in drops) {
      d.image.dispose();
    }
    super.dispose();
  }
}
