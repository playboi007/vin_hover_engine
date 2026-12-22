import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../morph/morph_recognizer.dart';

class SelfTestResult {
  const SelfTestResult(this.name, this.passed, this.detail);
  final String name;
  final bool passed;
  final String detail;
}

/// Runs in the live app. It sends synthetic mouse events through
/// GestureBinding.handlePointerEvent, so they go through the full pipeline:
/// the binding tap, the engine, the hit test and the real buttons.
class MorphSelfTest {
  MorphSelfTest({
    required this.recognizer,
    required this.linkButtonKey,
    required this.unlinkButtonKey,
  });

  final MorphRecognizer recognizer;
  final GlobalKey linkButtonKey;
  final GlobalKey unlinkButtonKey;

  static const int _device = 77;
  static int _nextPointer = 900000;

  Offset _pos = Offset.zero;

  HoverEngine get _engine => HoverEngine.instance;
  Duration get _stamp => Duration(microseconds: (_engine.now * 1e6).round());

  Future<void> run(void Function(SelfTestResult) report) async {
    recognizer.reset();
    final linkAt = _centerOf(linkButtonKey);
    if (linkAt == null) {
      report(
        const SelfTestResult(
          'Find the link button',
          false,
          'The button is not on the screen.',
        ),
      );
      return;
    }

    _engine.exclusiveDevice = _device;
    _pos = linkAt + const Offset(-80, -60);
    _send(
      PointerAddedEvent(
        timeStamp: _stamp,
        device: _device,
        kind: PointerDeviceKind.mouse,
        position: _pos,
      ),
    );

    try {
      // 1. The link button starts the sequence.
      await _moveTo(linkAt);
      await _click();
      final started = await _waitFor(
        () => recognizer.phase != MorphPhase.idle,
        0.5,
      );
      report(
        SelfTestResult(
          'Link button starts the morph',
          started,
          'Phase: ${recognizer.phase.name}',
        ),
      );
      if (!started) return;

      final revealed = await _waitFor(
        () => recognizer.phase == MorphPhase.revealed,
        3,
      );
      report(
        SelfTestResult(
          'Back widget is shown',
          revealed,
          'Phase: ${recognizer.phase.name}',
        ),
      );
      if (!revealed) return;

      // 2. The unlink icon on the back widget stops the link.
      final unlinkAt = _centerOf(unlinkButtonKey);
      if (unlinkAt == null) {
        report(
          const SelfTestResult(
            'Find the unlink icon',
            false,
            'The icon is not on the screen.',
          ),
        );
        return;
      }
      final mark = recognizer.history.length;
      await _moveTo(unlinkAt);
      await _click();
      final stopped = await _waitFor(
        () =>
            recognizer.phase == MorphPhase.unmorphing ||
            recognizer.phase == MorphPhase.idle,
        0.3,
      );
      final linked = recognizer.history.skip(mark).contains(MorphPhase.linked);
      report(
        SelfTestResult(
          'Unlink icon stops the link',
          stopped && !linked,
          'Phase: ${recognizer.phase.name}. Linked during test: $linked',
        ),
      );

      final front = await _waitFor(
        () => recognizer.phase == MorphPhase.idle,
        2,
      );
      report(
        SelfTestResult(
          'Card goes back to the front widget',
          front,
          'Phase: ${recognizer.phase.name}',
        ),
      );

      // 3. The pointer stays still. The dwell must not start a new morph.
      final mark2 = recognizer.history.length;
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final quiet = recognizer.history.length == mark2;
      report(
        SelfTestResult(
          'No new morph while the pointer stays still',
          quiet,
          quiet
              ? 'Phase: ${recognizer.phase.name}'
              : 'New phases: ${recognizer.history.skip(mark2).map((p) => p.name).join(', ')}',
        ),
      );
    } finally {
      _send(
        PointerRemovedEvent(
          timeStamp: _stamp,
          device: _device,
          kind: PointerDeviceKind.mouse,
          position: _pos,
        ),
      );
      _engine.exclusiveDevice = null;
    }
  }

  void _send(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);

  Offset? _centerOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Future<void> _moveTo(Offset target) async {
    const steps = 8;
    final from = _pos;
    for (var i = 1; i <= steps; i++) {
      final p = Offset.lerp(from, target, i / steps)!;
      _send(
        PointerHoverEvent(
          timeStamp: _stamp,
          device: _device,
          kind: PointerDeviceKind.mouse,
          position: p,
          delta: p - _pos,
        ),
      );
      _pos = p;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  Future<void> _click() async {
    final pointer = _nextPointer++;
    _send(
      PointerDownEvent(
        timeStamp: _stamp,
        pointer: pointer,
        device: _device,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
        position: _pos,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    _send(
      PointerUpEvent(
        timeStamp: _stamp,
        pointer: pointer,
        device: _device,
        kind: PointerDeviceKind.mouse,
        position: _pos,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }

  Future<bool> _waitFor(bool Function() test, double seconds) async {
    final end = _engine.now + seconds;
    while (_engine.now < end) {
      if (test()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    return test();
  }
}
