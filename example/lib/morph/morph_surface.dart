import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'morph_painters.dart';
import 'morph_recognizer.dart';

/// Draws a [MorphRecognizer]. It has no input logic of its own.
class MorphSurface extends StatefulWidget {
  const MorphSurface({
    super.key,
    required this.recognizer,
    required this.front,
    required this.back,
  });

  final MorphRecognizer recognizer;
  final Widget front;
  final Widget back;

  @override
  State<MorphSurface> createState() => _MorphSurfaceState();
}

class _MorphSurfaceState extends State<MorphSurface> {
  final _frontKey = GlobalKey();
  final _backKey = GlobalKey();
  final _portal = OverlayPortalController();

  MorphRecognizer get _r => widget.recognizer;

  @override
  void initState() {
    super.initState();
    _attach(widget.recognizer);
  }

  @override
  void didUpdateWidget(MorphSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recognizer != widget.recognizer) {
      _detach(oldWidget.recognizer);
      _attach(widget.recognizer);
    }
  }

  @override
  void dispose() {
    _detach(widget.recognizer);
    super.dispose();
  }

  void _attach(MorphRecognizer r) {
    r.snapshotProvider = _snapshot;
    r.addListener(_onChange);
  }

  void _detach(MorphRecognizer r) {
    r.removeListener(_onChange);
    if (r.snapshotProvider == _snapshot) r.snapshotProvider = null;
  }

  void _onChange() {
    if (!mounted) return;
    final needOverlay = _r.phase == MorphPhase.linked || _r.drops.isNotEmpty;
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
    final cell = _r.config.cellSize;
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
    final r = _r;
    final radius = BorderRadius.circular(r.config.borderRadius);
    final phase = r.phase;
    final showFront =
        phase != MorphPhase.revealed && phase != MorphPhase.linked;
    final backActive = phase == MorphPhase.revealed;
    final snap = r.snapshot;
    final painting =
        (phase == MorphPhase.morphing || phase == MorphPhase.unmorphing) &&
        snap != null;

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: HoverTarget(
        debugName: 'morph surface',
        recognizers: [r],
        child: MouseRegion(
          cursor: phase == MorphPhase.linked
              ? SystemMouseCursors.grabbing
              : MouseCursor.defer,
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
                  enabled: showFront,
                  child: IgnorePointer(
                    ignoring: !showFront,
                    child: Opacity(
                      opacity: showFront ? 1 : 0,
                      child: RepaintBoundary(
                        key: _frontKey,
                        child: widget.front,
                      ),
                    ),
                  ),
                ),
                if (painting)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: MorphWavePainter(
                        snapshot: snap,
                        origin: r.origin,
                        t: Curves.easeInOut.transform(r.morph),
                        band: r.config.band,
                      ),
                    ),
                  ),
                if (phase == MorphPhase.revealed && r.link > 0)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: LinkRingPainter(r.local, r.link),
                    ),
                  ),
                if (phase == MorphPhase.linked)
                  _LinkPlaceholder(radius: radius),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final r = _r;
    final radius = BorderRadius.circular(r.config.borderRadius);
    final snap = r.snapshot;
    final pixelAmount = ((r.speed - 150) / 1500).clamp(0.0, 1.0);

    return IgnorePointer(
      child: Stack(
        children: [
          for (final d in r.drops)
            Positioned(
              left: d.topLeft.dx,
              top: d.topLeft.dy,
              width: d.size.width,
              height: d.size.height,
              child: _CardShell(
                radius: radius,
                lifted: false,
                child: RawImage(
                  image: d.image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          if (r.phase == MorphPhase.linked && snap != null)
            Positioned(
              left: r.linkGlobal.dx - r.grab.dx,
              top: r.linkGlobal.dy - r.grab.dy,
              width: snap.size.width,
              height: snap.size.height,
              child: _CardShell(
                radius: radius,
                lifted: true,
                child: CustomPaint(
                  painter: FloatingCardPainter(
                    snap.back,
                    snap.backGrid,
                    pixelAmount,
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
