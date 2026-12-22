import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'morph_controller.dart';
import 'morph_painters.dart';

/// Draws a [MorphController]. It has no input logic of its own.
class MorphSurface extends StatefulWidget {
  const MorphSurface({
    super.key,
    required this.controller,
    required this.front,
    required this.back,
  });

  final MorphController controller;
  final Widget front;
  final Widget back;

  @override
  State<MorphSurface> createState() => _MorphSurfaceState();
}

class _MorphSurfaceState extends State<MorphSurface> {
  final _frontKey = GlobalKey();
  final _backKey = GlobalKey();
  final _portal = OverlayPortalController();

  MorphController get _morph => widget.controller;

  @override
  void initState() {
    super.initState();
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(MorphSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      _attach(widget.controller);
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    super.dispose();
  }

  void _attach(MorphController morph) => morph
    ..snapshotProvider = _snapshot
    ..addListener(_onChange);

  void _detach(MorphController morph) {
    morph.removeListener(_onChange);
    if (morph.snapshotProvider == _snapshot) morph.snapshotProvider = null;
  }

  void _onChange() {
    if (!mounted) return;
    final needOverlay =
        _morph.phase == MorphPhase.linked || _morph.drops.isNotEmpty;
    if (needOverlay && !_portal.isShowing) {
      _portal.show();
    } else if (!needOverlay && _portal.isShowing) {
      _portal.hide();
    }
    setState(() {});
  }

  Future<MorphSnapshot?> _snapshot() async {
    // Wait until the current frame is painted, so both boundaries are fresh.
    final painted = Completer<void>();
    SchedulerBinding.instance.addPostFrameCallback((_) => painted.complete());
    SchedulerBinding.instance.scheduleFrame();
    await painted.future;
    if (!mounted) return null;

    final ratio = MediaQuery.devicePixelRatioOf(context);
    final front =
        _frontKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    final back =
        _backKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (front == null || back == null || !front.hasSize) return null;

    // Start both captures before the first await, in the same frame.
    final frontFuture = front.toImage(pixelRatio: ratio);
    final backFuture = back.toImage(pixelRatio: ratio);
    final a = await frontFuture;
    final b = await backFuture;
    final cell = _morph.config.cellSize;
    return MorphSnapshot(
      front: a,
      back: b,
      frontGrid: await CellGrid.fromImage(a, cell, ratio),
      backGrid: await CellGrid.fromImage(b, cell, ratio),
      size: front.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final morph = _morph;
    final radius = BorderRadius.circular(morph.config.borderRadius);
    final phase = morph.phase;
    final frontActive =
        phase == MorphPhase.idle || phase == MorphPhase.capturing;
    final backActive = phase == MorphPhase.revealed;
    final showFront = !backActive && phase != MorphPhase.linked;
    final snap = morph.snapshot;

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: HoverTarget(
        debugName: 'morph surface',
        controller: morph.hover,
        recognizers: morph.recognizers,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              HoverEnabled(
                enabled: backActive,
                child: IgnorePointer(
                  ignoring: !backActive,
                  child: RepaintBoundary(key: _backKey, child: widget.back),
                ),
              ),
              HoverEnabled(
                enabled: frontActive,
                child: IgnorePointer(
                  ignoring: !frontActive,
                  child: Opacity(
                    opacity: showFront ? 1 : 0,
                    child: RepaintBoundary(key: _frontKey, child: widget.front),
                  ),
                ),
              ),
              if (snap != null &&
                  (phase == MorphPhase.morphing ||
                      phase == MorphPhase.unmorphing))
                IgnorePointer(
                  child: CustomPaint(
                    painter: MorphWavePainter(
                      snapshot: snap,
                      origin: morph.origin,
                      morph: morph.morph,
                      band: morph.config.band,
                    ),
                  ),
                ),
              if (phase == MorphPhase.revealed)
                IgnorePointer(
                  child: CustomPaint(
                    painter: LinkRingPainter(
                      morph.hover.state,
                      morph.hover.progress<Link>(),
                    ),
                  ),
                ),
              if (phase == MorphPhase.linked) _LinkPlaceholder(radius: radius),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final morph = _morph;
    final radius = BorderRadius.circular(morph.config.borderRadius);
    final snap = morph.snapshot;

    return IgnorePointer(
      child: Stack(
        children: [
          for (final drop in morph.drops)
            Positioned.fromRect(
              rect: drop.topLeft & drop.size,
              child: _CardShell(
                radius: radius,
                lifted: false,
                child: RawImage(
                  image: drop.image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          if (morph.phase == MorphPhase.linked && snap != null)
            ValueListenableBuilder(
              valueListenable: morph.hover.state,
              builder: (_, state, _) => Positioned.fromRect(
                rect: (state.global - morph.grab) & snap.size,
                child: _CardShell(
                  radius: radius,
                  lifted: true,
                  child: CustomPaint(
                    painter: FloatingCardPainter(
                      snap.back,
                      snap.backGrid,
                      ((state.speed - 150) / 1500).clamp(0.0, 1.0),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.radius,
    required this.lifted,
    required this.child,
  });

  final BorderRadius radius;
  final bool lifted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            blurRadius: lifted ? 28 : 10,
            offset: Offset(0, lifted ? 14 : 4),
            color: const Color(
              0xFF1B2430,
            ).withValues(alpha: lifted ? 0.3 : 0.18),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }
}

class _LinkPlaceholder extends StatelessWidget {
  const _LinkPlaceholder({required this.radius});
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFD5DADF),
        borderRadius: radius,
        border: Border.all(color: const Color(0xFF8A96A3), width: 2),
      ),
      child: const Center(
        child: Text(
          'Card is linked. Click anywhere to drop it.',
          style: TextStyle(color: Color(0xFF1B2430)),
        ),
      ),
    );
  }
}
