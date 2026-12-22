import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

class MorphConfig {
  const MorphConfig({
    this.dwellTime = const Duration(milliseconds: 350),
    this.morphTime = const Duration(milliseconds: 700),
    this.linkDelay = const Duration(milliseconds: 150),
    this.linkTime = const Duration(milliseconds: 700),
    this.cellSize = 10,
    this.band = 70,
    this.borderRadius = 18,
  });

  /// How long the pointer rests before the morph starts.
  final Duration dwellTime;
  final Duration morphTime;

  /// The time between the end of the morph and the start of the link ring.
  final Duration linkDelay;

  /// The time to fill the link ring.
  final Duration linkTime;

  /// Logical pixels of one pixel block.
  final double cellSize;

  /// Width of the pixelated wave front, in logical pixels.
  final double band;

  final double borderRadius;
}

/// Average color of each cell of a snapshot.
class CellGrid {
  CellGrid._(this.cols, this.rows, this.cell, this.colors);

  final int cols;
  final int rows;

  /// Cell size in logical pixels.
  final double cell;
  final List<Color> colors;

  Color at(int i, int j) =>
      colors[j.clamp(0, rows - 1) * cols + i.clamp(0, cols - 1)];

  static Future<CellGrid> fromImage(
    ui.Image img,
    double cellLogical,
    double ratio,
  ) async {
    final data = await img.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final bytes = data!.buffer.asUint8List();
    final w = img.width;
    final h = img.height;
    final c = math.max(1, (cellLogical * ratio).round());
    final cols = (w / c).ceil();
    final rows = (h / c).ceil();
    final step = math.max(1, c ~/ 4);
    final colors = List<Color>.filled(cols * rows, const Color(0x00000000));

    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        var r = 0, g = 0, b = 0, a = 0, n = 0;
        final x0 = i * c, y0 = j * c;
        final x1 = math.min(x0 + c, w), y1 = math.min(y0 + c, h);
        for (var y = y0; y < y1; y += step) {
          for (var x = x0; x < x1; x += step) {
            final k = (y * w + x) * 4;
            r += bytes[k];
            g += bytes[k + 1];
            b += bytes[k + 2];
            a += bytes[k + 3];
            n++;
          }
        }
        if (n > 0) {
          colors[j * cols + i] = Color.fromARGB(a ~/ n, r ~/ n, g ~/ n, b ~/ n);
        }
      }
    }
    return CellGrid._(cols, rows, c / ratio, colors);
  }
}

class MorphSnapshot {
  MorphSnapshot({
    required this.front,
    required this.back,
    required this.frontGrid,
    required this.backGrid,
    required this.size,
  });

  final ui.Image front;
  final ui.Image back;
  final CellGrid frontGrid;
  final CellGrid backGrid;
  final Size size;

  void dispose() {
    front.dispose();
    back.dispose();
  }
}

class MorphDrop {
  MorphDrop(this.image, this.topLeft, this.size);
  final ui.Image image;
  final Offset topLeft;
  final Size size;
}

Rect _imageRect(ui.Image img) =>
    Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());

double _cellNoise(int i, int j) {
  final v = math.sin(i * 12.9898 + j * 78.233) * 43758.5453;
  return v - v.floorToDouble();
}

/// Draws the wave: front outside, pixel blocks in the band, back inside.
class MorphWavePainter extends CustomPainter {
  MorphWavePainter({
    required this.snapshot,
    required this.origin,
    required this.morph,
    required this.band,
  }) : super(repaint: morph);

  final MorphSnapshot snapshot;
  final Offset origin;
  final Animation<double> morph;
  final double band;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOut.transform(morph.value);
    final a = snapshot.front;
    final b = snapshot.back;
    final gridA = snapshot.frontGrid;
    final gridB = snapshot.backGrid;
    final dst = Offset.zero & size;
    final imgPaint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(a, _imageRect(a), dst, imgPaint);

    final cell = gridA.cell;
    final corners = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    final far = corners.map((c) => (c - origin).distance).reduce(math.max);
    final r = t * (far + band + cell * 2);
    final inner = r - band;

    if (inner > 0) {
      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: origin, radius: inner)),
      );
      canvas.drawImageRect(b, _imageRect(b), dst, imgPaint);
      canvas.restore();
    }

    final block = Paint();
    for (var j = 0; j < gridA.rows; j++) {
      for (var i = 0; i < gridA.cols; i++) {
        final center = Offset((i + 0.5) * cell, (j + 0.5) * cell);
        final d =
            (center - origin).distance + (_cellNoise(i, j) - 0.5) * cell * 1.5;
        if (d > r || d < inner - cell * 2) continue;

        final k = ((r - d) / band).clamp(0.0, 1.0);
        // Bigger blocks in the middle of the band (1x1 up to 3x3 cells).
        final f = 1 + (math.sin(k * math.pi) * 2.2).floor();
        final si = (i ~/ f) * f;
        final sj = (j ~/ f) * f;
        block.color = Color.lerp(
          gridA.at(si, sj),
          gridB.at(si, sj),
          Curves.easeIn.transform(k),
        )!;
        canvas.drawRect(
          Rect.fromLTWH(i * cell, j * cell, cell + 0.6, cell + 0.6),
          block,
        );
      }
    }
  }

  @override
  bool shouldRepaint(MorphWavePainter old) =>
      old.snapshot != snapshot || old.origin != origin || old.morph != morph;
}

/// The link ring at the pointer. The engine repaints it, with no rebuild.
class LinkRingPainter extends CustomPainter {
  LinkRingPainter(this.state, this.progress)
    : super(repaint: Listenable.merge([state, progress]));

  final ValueListenable<HoverState> state;
  final ValueListenable<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.value == 0) return;
    final center = state.value.local;
    const radius = 18.0;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x551B2430);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF1B2430);
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.value,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant LinkRingPainter old) =>
      old.state != state || old.progress != progress;
}

/// The dragged card. It pixelates more when it moves faster.
class FloatingCardPainter extends CustomPainter {
  FloatingCardPainter(this.img, this.grid, this.amount);

  final ui.Image img;
  final CellGrid grid;
  final double amount;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      img,
      _imageRect(img),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    if (amount < 0.02) return;

    final cell = grid.cell;
    final f = amount > 0.5 ? 2 : 1;
    final block = Paint();
    for (var j = 0; j < grid.rows; j++) {
      for (var i = 0; i < grid.cols; i++) {
        final c = grid.at((i ~/ f) * f, (j ~/ f) * f);
        block.color = c.withValues(alpha: c.a * amount);
        canvas.drawRect(
          Rect.fromLTWH(i * cell, j * cell, cell + 0.6, cell + 0.6),
          block,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant FloatingCardPainter old) =>
      old.amount != amount || old.img != img;
}
