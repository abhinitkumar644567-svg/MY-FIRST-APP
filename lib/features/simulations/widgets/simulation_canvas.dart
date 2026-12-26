import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Clean, lightweight Flutter CustomPainter canvas for interactive derivations,
/// pure math graphing labs, biology curves, and offline PhET visual fallbacks.
class SimulationCanvas extends StatelessWidget {
  const SimulationCanvas({
    super.key,
    required this.kind,
    required this.value,
    required this.min,
    required this.max,
    required this.accentColor,
    this.animationPhase = 0.0,
  });

  final String kind;
  final double value;
  final double min;
  final double max;
  final Color accentColor;
  final double animationPhase;

  double get _normalized =>
      (max - min).abs() < 0.0001 ? 0.5 : ((value - min) / (max - min)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 210,
        width: double.infinity,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B26) : const Color(0xFFF6F9FC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.glass.cardBorder),
        ),
        child: CustomPaint(
          painter: _LabCanvasPainter(
            kind: kind,
            t: _normalized,
            phase: animationPhase,
            accent: accentColor,
            gridColor: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
            inkColor: isDark
                ? Colors.white.withValues(alpha: 0.72)
                : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }
}

class _LabCanvasPainter extends CustomPainter {
  _LabCanvasPainter({
    required this.kind,
    required this.t,
    required this.phase,
    required this.accent,
    required this.gridColor,
    required this.inkColor,
  });

  final String kind;
  final double t;
  final double phase;
  final Color accent;
  final Color gridColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    switch (kind) {
      case 'field_vectors':
        _drawFieldVectors(canvas, size);
      case 'capacitor_plates':
        _drawCapacitor(canvas, size);
      case 'optics_ray':
        _drawOptics(canvas, size);
      case 'bohr_orbit':
        _drawBohrOrbits(canvas, size);
      case 'phasor_circuit':
        _drawPhasor(canvas, size);
      case 'decay_curve':
        _drawDecayCurve(canvas, size);
      case 'molecule_geometry':
        _drawMolecule(canvas, size);
      case 'calculus_graph':
        _drawCalculusGraph(canvas, size);
      case 'genetics_curve':
        _drawGeneticsBars(canvas, size);
      default:
        _drawWave(canvas, size);
    }
  }

  void _drawGrid(Canvas canvas, Size size) {
    final p = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    const step = 28.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  void _drawWave(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final freq = 1.5 + t * 4.5;
    final amp = 22.0 + t * 42.0;

    final axis = Paint()
      ..color = gridColor.withValues(alpha: 0.25)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(14, midY), Offset(size.width - 14, midY), axis);

    final path = Path();
    for (double x = 14; x <= size.width - 14; x += 2) {
      final nx = (x - 14) / (size.width - 28);
      final y = midY - math.sin(nx * freq * 2 * math.pi + phase) * amp;
      if (x == 14) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round,
    );

    final harmonic = Path();
    for (double x = 14; x <= size.width - 14; x += 2) {
      final nx = (x - 14) / (size.width - 28);
      final y = midY - math.sin(nx * freq * 2 * math.pi - phase * 0.7) * (amp * 0.55);
      if (x == 14) {
        harmonic.moveTo(x, y);
      } else {
        harmonic.lineTo(x, y);
      }
    }
    canvas.drawPath(
      harmonic,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  void _drawFieldVectors(Canvas canvas, Size size) {
    final sep = 36.0 + t * 56.0;
    final c = Offset(size.width / 2, size.height / 2);
    final qPlus = Offset(c.dx - sep, c.dy);
    final qMinus = Offset(c.dx + sep, c.dy);

    final vecPaint = Paint()
      ..color = accent.withValues(alpha: 0.55)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (var gx = 28.0; gx < size.width - 20; gx += 34) {
      for (var gy = 28.0; gy < size.height - 20; gy += 34) {
        final pt = Offset(gx, gy);
        final r1 = pt - qPlus;
        final r2 = pt - qMinus;
        final d1 = math.max(18.0, r1.distance);
        final d2 = math.max(18.0, r2.distance);
        final e = (r1 / (d1 * d1)) - (r2 / (d2 * d2));
        if (e.distance < 0.00001) continue;
        final dir = e / e.distance;
        final len = (10.0 + (e.distance * 4500)).clamp(7.0, 18.0);
        canvas.drawLine(pt - dir * (len * 0.35), pt + dir * (len * 0.65), vecPaint);
        canvas.drawCircle(pt + dir * (len * 0.65), 1.8, Paint()..color = accent);
      }
    }

    canvas.drawCircle(qPlus, 14, Paint()..color = const Color(0xFFEF4444));
    canvas.drawCircle(qMinus, 14, Paint()..color = const Color(0xFF2563EB));
    _drawLabel(canvas, '+', qPlus, Colors.white, 16);
    _drawLabel(canvas, '−', qMinus, Colors.white, 16);
  }

  void _drawCapacitor(Canvas canvas, Size size) {
    final gap = 36.0 + t * 88.0;
    final c = Offset(size.width / 2, size.height / 2);
    final plateH = size.height * 0.62;
    const plateW = 14.0;

    final leftPlate = Rect.fromCenter(
      center: Offset(c.dx - gap / 2 - plateW / 2, c.dy),
      width: plateW,
      height: plateH,
    );
    final rightPlate = Rect.fromCenter(
      center: Offset(c.dx + gap / 2 + plateW / 2, c.dy),
      width: plateW,
      height: plateH,
    );

    final fieldPaint = Paint()
      ..color = accent.withValues(alpha: 0.45)
      ..strokeWidth = 1.6;
    for (var i = -2; i <= 2; i++) {
      final y = c.dy + i * (plateH / 6);
      canvas.drawLine(Offset(leftPlate.right + 4, y), Offset(rightPlate.left - 4, y), fieldPaint);
      canvas.drawCircle(Offset(rightPlate.left - 7, y), 2.2, Paint()..color = accent);
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(leftPlate, const Radius.circular(5)),
      Paint()..color = const Color(0xFFEF4444),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rightPlate, const Radius.circular(5)),
      Paint()..color = const Color(0xFF2563EB),
    );
    _drawLabel(canvas, '+Q', Offset(leftPlate.center.dx - 24, c.dy), inkColor, 12);
    _drawLabel(canvas, '−Q', Offset(rightPlate.center.dx + 24, c.dy), inkColor, 12);
  }

  void _drawOptics(Canvas canvas, Size size) {
    final midX = size.width / 2;
    final midY = size.height / 2;
    final n2 = 1.0 + t * 1.4;
    const incAngle = 0.72;
    final sinR = (math.sin(incAngle) / n2).clamp(-0.98, 0.98);
    final refrAngle = math.asin(sinR);

    canvas.drawRect(
      Rect.fromLTRB(midX, 0, size.width, size.height),
      Paint()..color = accent.withValues(alpha: 0.10 + t * 0.10),
    );
    canvas.drawLine(
      Offset(midX, 0),
      Offset(midX, size.height),
      Paint()
        ..color = accent.withValues(alpha: 0.6)
        ..strokeWidth = 1.6,
    );
    canvas.drawLine(
      Offset(20, midY),
      Offset(size.width - 20, midY),
      Paint()
        ..color = inkColor.withValues(alpha: 0.3)
        ..strokeWidth = 1,
    );

    const len = 130.0;
    final start = Offset(midX - math.cos(incAngle) * len, midY - math.sin(incAngle) * len);
    final end = Offset(midX + math.cos(refrAngle) * len, midY + math.sin(refrAngle) * len);

    final rayPaint = Paint()
      ..color = const Color(0xFFF59E0B)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, Offset(midX, midY), rayPaint);
    canvas.drawLine(
      Offset(midX, midY),
      end,
      Paint()
        ..color = accent
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset(midX, midY), 4, Paint()..color = inkColor);
  }

  void _drawBohrOrbits(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final activeOrbit = (1 + (t * 3).round()).clamp(1, 4);

    for (var n = 1; n <= 4; n++) {
      final r = 18.0 + n * 18.5;
      final isActive = n == activeOrbit;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = isActive ? accent : inkColor.withValues(alpha: 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.4 : 1.2,
      );
      if (isActive) {
        final angle = phase + t * 2.5;
        final electron = Offset(c.dx + math.cos(angle) * r, c.dy + math.sin(angle) * r);
        canvas.drawCircle(electron, 6, Paint()..color = accent);
      }
    }
    canvas.drawCircle(c, 9, Paint()..color = const Color(0xFFEF4444));
    _drawLabel(canvas, '+', c, Colors.white, 12);
  }

  void _drawPhasor(Canvas canvas, Size size) {
    final origin = Offset(size.width * 0.30, size.height * 0.65);
    final rLen = 78.0;
    final xlLen = 30.0 + t * 88.0;
    final xcLen = 88.0 - t * 50.0;
    final netY = xlLen - xcLen;

    // Reference axes
    canvas.drawLine(
      Offset(24, origin.dy),
      Offset(size.width - 24, origin.dy),
      Paint()
        ..color = inkColor.withValues(alpha: 0.25)
        ..strokeWidth = 1.2,
    );
    canvas.drawLine(
      Offset(origin.dx, 20),
      Offset(origin.dx, size.height - 20),
      Paint()
        ..color = inkColor.withValues(alpha: 0.25)
        ..strokeWidth = 1.2,
    );

    final vrEnd = Offset(origin.dx + rLen, origin.dy);
    final vlEnd = Offset(origin.dx, origin.dy - xlLen * 0.72);
    final zEnd = Offset(origin.dx + rLen, origin.dy - netY * 0.72);

    canvas.drawLine(origin, vrEnd, Paint()..color = const Color(0xFF10B981)..strokeWidth = 3);
    canvas.drawLine(origin, vlEnd, Paint()..color = const Color(0xFF6366F1)..strokeWidth = 2.6);
    canvas.drawLine(origin, zEnd, Paint()..color = accent..strokeWidth = 3.2);
    canvas.drawCircle(zEnd, 5, Paint()..color = accent);
    _drawLabel(canvas, 'V_R', Offset(vrEnd.dx + 14, vrEnd.dy + 12), inkColor, 11);
    _drawLabel(canvas, 'Z', Offset(zEnd.dx + 12, zEnd.dy - 10), accent, 12);
  }

  void _drawDecayCurve(Canvas canvas, Size size) {
    const pad = 26.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;
    final origin = Offset(pad, size.height - pad);
    final lambda = 0.7 + t * 4.0;

    final axis = Paint()
      ..color = inkColor.withValues(alpha: 0.4)
      ..strokeWidth = 1.4;
    canvas.drawLine(origin, Offset(size.width - pad, origin.dy), axis);
    canvas.drawLine(origin, Offset(origin.dx, pad), axis);

    final path = Path()..moveTo(origin.dx, pad + 6);
    final fill = Path()
      ..moveTo(origin.dx, origin.dy)
      ..lineTo(origin.dx, pad + 6);

    for (double x = 0; x <= w; x += 2) {
      final nx = x / w;
      final y = origin.dy - math.exp(-lambda * nx) * (h - 6);
      path.lineTo(origin.dx + x, y);
      fill.lineTo(origin.dx + x, y);
    }
    fill.lineTo(origin.dx + w, origin.dy);
    fill.close();

    canvas.drawPath(fill, Paint()..color = accent.withValues(alpha: 0.14));
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );
  }

  void _drawMolecule(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final count = (2 + (t * 4).round()).clamp(2, 6);
    const radius = 62.0;

    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (2 * math.pi * i / count) + phase * 0.2;
      final atom = Offset(c.dx + math.cos(angle) * radius, c.dy + math.sin(angle) * radius);
      canvas.drawLine(
        c,
        atom,
        Paint()
          ..color = inkColor.withValues(alpha: 0.45)
          ..strokeWidth = 4,
      );
      canvas.drawCircle(atom, 14, Paint()..color = accent.withValues(alpha: 0.85));
    }
    canvas.drawCircle(c, 20, Paint()..color = const Color(0xFF0F172A));
  }

  void _drawCalculusGraph(Canvas canvas, Size size) {
    const pad = 26.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;
    final originY = size.height - pad;
    final limitX = pad + (0.25 + t * 0.70) * w;

    final axis = Paint()
      ..color = inkColor.withValues(alpha: 0.4)
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(pad, originY), Offset(size.width - pad, originY), axis);
    canvas.drawLine(Offset(pad, pad), Offset(pad, originY), axis);

    final curve = Path();
    final area = Path()..moveTo(pad, originY);
    for (double x = 0; x <= w; x += 2) {
      final nx = x / w;
      final val = 0.15 + 0.75 * math.sin(nx * math.pi * 0.92).abs();
      final px = pad + x;
      final py = originY - val * (h - 10);
      if (x == 0) {
        curve.moveTo(px, py);
      } else {
        curve.lineTo(px, py);
      }
      if (px <= limitX) {
        area.lineTo(px, py);
      }
    }
    area.lineTo(limitX, originY);
    area.close();

    canvas.drawPath(area, Paint()..color = accent.withValues(alpha: 0.22));
    canvas.drawPath(
      curve,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );
    canvas.drawLine(
      Offset(limitX, originY),
      Offset(limitX, pad + 18),
      Paint()
        ..color = accent.withValues(alpha: 0.6)
        ..strokeWidth = 1.6,
    );
  }

  void _drawGeneticsBars(Canvas canvas, Size size) {
    // Hardy-Weinberg live distribution p^2, 2pq, q^2
    final p = 0.1 + t * 0.8;
    final q = 1.0 - p;
    final bars = [
      ('p² (AA)', p * p, accent),
      ('2pq (Aa)', 2 * p * q, const Color(0xFF14B8A6)),
      ('q² (aa)', q * q, const Color(0xFFF59E0B)),
    ];
    final maxBarH = size.height - 58;
    const barW = 58.0;
    final spacing = (size.width - bars.length * barW) / (bars.length + 1);

    for (var i = 0; i < bars.length; i++) {
      final x = spacing + i * (barW + spacing);
      final h = math.max(8.0, bars[i].$2 * maxBarH);
      final y = size.height - 34 - h;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, barW, h), const Radius.circular(10)),
        Paint()..color = bars[i].$3,
      );
      _drawLabel(
        canvas,
        '${(bars[i].$2 * 100).round()}%',
        Offset(x + barW / 2, y - 10),
        inkColor,
        11.5,
      );
      _drawLabel(
        canvas,
        bars[i].$1,
        Offset(x + barW / 2, size.height - 18),
        inkColor,
        11,
      );
    }
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double size,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _LabCanvasPainter old) =>
      old.kind != kind || old.t != t || old.phase != phase || old.accent != accent;
}
