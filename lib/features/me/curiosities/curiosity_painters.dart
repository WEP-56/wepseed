import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'solar_almanac.dart';
import 'specimen_catalog.dart';

/// Restrained seasonal paper-and-ink tones.
class SeasonPalette {
  const SeasonPalette({
    required this.accent,
    required this.tint,
    required this.particle,
    required this.seal,
  });

  final Color accent;
  final Color tint;
  final Color particle;
  final Color seal;

  static SeasonPalette of(SeasonKind season, bool isDark) {
    final seal = isDark ? const Color(0xFFD65E50) : const Color(0xFFB33B2E);
    return switch (season) {
      SeasonKind.spring => SeasonPalette(
        accent: isDark ? const Color(0xFF8CB490) : const Color(0xFF4F7354),
        tint: isDark
            ? const Color(0xFF8CB490).withValues(alpha: 0.08)
            : const Color(0xFF5A805F).withValues(alpha: 0.055),
        particle: isDark ? const Color(0xFFE6C6CC) : const Color(0xFFC48C98),
        seal: seal,
      ),
      SeasonKind.summer => SeasonPalette(
        accent: isDark ? const Color(0xFF7CB6AC) : const Color(0xFF396E67),
        tint: isDark
            ? const Color(0xFF7CB6AC).withValues(alpha: 0.08)
            : const Color(0xFF3D746D).withValues(alpha: 0.055),
        particle: isDark ? const Color(0xFFE6D58F) : const Color(0xFF8E9F58),
        seal: seal,
      ),
      SeasonKind.autumn => SeasonPalette(
        accent: isDark ? const Color(0xFFD29E68) : const Color(0xFF9E6431),
        tint: isDark
            ? const Color(0xFFD29E68).withValues(alpha: 0.08)
            : const Color(0xFFA86C37).withValues(alpha: 0.055),
        particle: isDark ? const Color(0xFFD9A260) : const Color(0xFFB87B36),
        seal: seal,
      ),
      SeasonKind.winter => SeasonPalette(
        accent: isDark ? const Color(0xFF98AEC6) : const Color(0xFF536980),
        tint: isDark
            ? const Color(0xFF98AEC6).withValues(alpha: 0.08)
            : const Color(0xFF5A718A).withValues(alpha: 0.055),
        particle: isDark ? const Color(0xFFDCE6F2) : const Color(0xFF7C92AB),
        seal: seal,
      ),
    };
  }
}

/// Astronomically accurate lunar disc renderer.
/// [fraction] is 0.0 (New) .. 0.25 (First Quarter) .. 0.5 (Full) .. 0.75 (Last Quarter).
class MoonPhasePainter extends CustomPainter {
  const MoonPhasePainter({
    required this.fraction,
    required this.litColor,
    required this.shadowColor,
    required this.ringColor,
  });

  final double fraction;
  final Color litColor;
  final Color shadowColor;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) * 0.44;
    final center = Offset(size.width / 2, size.height / 2);
    final circleRect = Rect.fromCircle(center: center, radius: r);

    // Base dark disc
    canvas.drawCircle(center, r, Paint()..color = shadowColor);

    final f = ((fraction % 1.0) + 1.0) % 1.0;
    final waxing = f < 0.5;
    final cosPhase = math.cos(2.0 * math.pi * f); // 1 at new, -1 at full
    final termRx = r * cosPhase.abs();

    final litPath = Path();
    if (f > 0.02 && f < 0.98) {
      if (f > 0.48 && f < 0.52) {
        litPath.addOval(circleRect);
      } else {
        // Outer lit limb semicircle
        final outerStart = waxing ? -math.pi / 2 : math.pi / 2;
        litPath.addArc(circleRect, outerStart, math.pi);

        // Inner elliptical terminator returning to start
        final ellipseRect = Rect.fromCenter(
          center: center,
          width: math.max(0.01, termRx * 2),
          height: r * 2,
        );
        final isGibbous = f > 0.25 && f < 0.75;
        if (waxing) {
          // From bottom (+pi/2) back to top (-pi/2)
          litPath.arcTo(
            ellipseRect,
            math.pi / 2,
            isGibbous ? math.pi : -math.pi,
            false,
          );
        } else {
          // From top (-pi/2) back to bottom (+pi/2)
          litPath.arcTo(
            ellipseRect,
            -math.pi / 2,
            isGibbous ? math.pi : -math.pi,
            false,
          );
        }
        litPath.close();
      }
      canvas.drawPath(litPath, Paint()..color = litColor);
    }

    // Fine rim ring
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(covariant MoonPhasePainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.litColor != litColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.ringColor != ringColor;
  }
}

/// Bespoke fine-line stamp glyph painter for every specimen in the Cabinet.
class SpecimenGlyphPainter extends CustomPainter {
  const SpecimenGlyphPainter({
    required this.def,
    required this.color,
    required this.accentColor,
    required this.unlocked,
  });

  final SpecimenDef def;
  final Color color;
  final Color accentColor;
  final bool unlocked;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final cx = size.width / 2;
    final cy = size.height / 2;
    final c = Offset(cx, cy);
    final u = s / 36.0;

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (unlocked ? 1.45 : 1.15) * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final accentStroke = Paint()
      ..color = unlocked ? accentColor : color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45 * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final accentFill = Paint()
      ..color = unlocked ? accentColor : color.withValues(alpha: 0.4)
      ..style = PaintingStyle.fill;

    switch (def.glyph) {
      case SpecimenGlyph.moonPhase:
        MoonPhasePainter(
          fraction: def.moonFraction ?? 0.5,
          litColor: unlocked ? accentColor : color.withValues(alpha: 0.45),
          shadowColor: color.withValues(alpha: 0.08),
          ringColor: color.withValues(alpha: 0.7),
        ).paint(canvas, size);

      case SpecimenGlyph.springSprout:
        // Curved stem + two tender leaves
        final stem = Path()
          ..moveTo(cx, cy + 10 * u)
          ..quadraticBezierTo(cx - 1 * u, cy + 1 * u, cx, cy - 8 * u);
        canvas.drawPath(stem, stroke);
        final leftLeaf = Path()
          ..moveTo(cx, cy + 1 * u)
          ..quadraticBezierTo(cx - 9 * u, cy - 1 * u, cx - 8 * u, cy - 8 * u)
          ..quadraticBezierTo(cx - 2 * u, cy - 7 * u, cx, cy + 1 * u);
        final rightLeaf = Path()
          ..moveTo(cx, cy - 2 * u)
          ..quadraticBezierTo(cx + 9 * u, cy - 4 * u, cx + 8 * u, cy - 10 * u)
          ..quadraticBezierTo(cx + 2 * u, cy - 9 * u, cx, cy - 2 * u);
        canvas.drawPath(leftLeaf, accentStroke);
        canvas.drawPath(rightLeaf, stroke);
        canvas.drawLine(
          Offset(cx - 5 * u, cy + 10 * u),
          Offset(cx + 5 * u, cy + 10 * u),
          stroke,
        );

      case SpecimenGlyph.summerSun:
        canvas.drawCircle(c, 5.2 * u, accentStroke);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final r1 = 8.2 * u;
          final r2 = (i.isEven ? 12.2 : 10.6) * u;
          canvas.drawLine(
            Offset(cx + math.cos(a) * r1, cy + math.sin(a) * r1),
            Offset(cx + math.cos(a) * r2, cy + math.sin(a) * r2),
            i.isEven ? accentStroke : stroke,
          );
        }

      case SpecimenGlyph.autumnLeaf:
        // Ginkgo fan silhouette
        final fan = Path()
          ..moveTo(cx, cy + 5 * u)
          ..quadraticBezierTo(cx - 11 * u, cy + 1 * u, cx - 9 * u, cy - 7 * u)
          ..quadraticBezierTo(cx - 3 * u, cy - 11 * u, cx, cy - 6 * u)
          ..quadraticBezierTo(cx + 3 * u, cy - 11 * u, cx + 9 * u, cy - 7 * u)
          ..quadraticBezierTo(cx + 11 * u, cy + 1 * u, cx, cy + 5 * u);
        canvas.drawPath(fan, accentStroke);
        canvas.drawLine(
          Offset(cx, cy + 5 * u),
          Offset(cx - 1 * u, cy + 11.5 * u),
          stroke,
        );

      case SpecimenGlyph.winterSnow:
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          final tip = Offset(
            cx + math.cos(a) * 11 * u,
            cy + math.sin(a) * 11 * u,
          );
          canvas.drawLine(c, tip, stroke);
          final mid = Offset(
            cx + math.cos(a) * 6.8 * u,
            cy + math.sin(a) * 6.8 * u,
          );
          for (final side in const [-0.6, 0.6]) {
            canvas.drawLine(
              mid,
              Offset(
                mid.dx + math.cos(a + side) * 3.4 * u,
                mid.dy + math.sin(a + side) * 3.4 * u,
              ),
              accentStroke,
            );
          }
        }
        canvas.drawCircle(c, 2 * u, accentFill);

      case SpecimenGlyph.shichenDial:
        canvas.drawCircle(c, 11 * u, stroke);
        final idx = def.shichenIndex ?? 0;
        final handAngle = -math.pi / 2 + idx * (math.pi / 6);
        canvas.drawLine(
          c,
          Offset(
            cx + math.cos(handAngle) * 7.5 * u,
            cy + math.sin(handAngle) * 7.5 * u,
          ),
          accentStroke,
        );
        for (var i = 0; i < 12; i++) {
          final a = -math.pi / 2 + i * (math.pi / 6);
          final isMark = i == idx;
          final r1 = (isMark ? 8.2 : 9.4) * u;
          final r2 = 11 * u;
          canvas.drawLine(
            Offset(cx + math.cos(a) * r1, cy + math.sin(a) * r1),
            Offset(cx + math.cos(a) * r2, cy + math.sin(a) * r2),
            isMark ? accentStroke : stroke,
          );
        }
        canvas.drawCircle(c, 1.6 * u, accentFill);

      case SpecimenGlyph.calendarStamp:
        // Postage-style circular postmark with wave lines
        canvas.drawCircle(c, 10.2 * u, stroke);
        canvas.drawCircle(c, 7.6 * u, accentStroke..strokeWidth = 0.9 * u);
        canvas.drawLine(
          Offset(cx - 5.5 * u, cy - 1.5 * u),
          Offset(cx + 5.5 * u, cy - 1.5 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 4.5 * u, cy + 2.2 * u),
          Offset(cx + 4.5 * u, cy + 2.2 * u),
          accentStroke,
        );

      case SpecimenGlyph.bookPage:
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 17 * u, height: 21 * u),
          Radius.circular(2.2 * u),
        );
        canvas.drawRRect(rect, stroke);
        canvas.drawLine(
          Offset(cx - 4.5 * u, cy - 5 * u),
          Offset(cx + 4.5 * u, cy - 5 * u),
          accentStroke,
        );
        canvas.drawLine(
          Offset(cx - 4.5 * u, cy - 0.5 * u),
          Offset(cx + 4.5 * u, cy - 0.5 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 4.5 * u, cy + 4 * u),
          Offset(cx + 2 * u, cy + 4 * u),
          stroke,
        );

      case SpecimenGlyph.bookmarkCorner:
        final p = Path()
          ..moveTo(cx - 6.5 * u, cy - 10 * u)
          ..lineTo(cx + 6.5 * u, cy - 10 * u)
          ..lineTo(cx + 6.5 * u, cy + 10 * u)
          ..lineTo(cx, cy + 5 * u)
          ..lineTo(cx - 6.5 * u, cy + 10 * u)
          ..close();
        canvas.drawPath(p, accentStroke);

      case SpecimenGlyph.lantern:
        canvas.drawLine(
          Offset(cx, cy - 11.5 * u),
          Offset(cx, cy - 8 * u),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 12 * u, height: 15 * u),
            Radius.circular(5.5 * u),
          ),
          stroke,
        );
        canvas.drawCircle(c, 2.2 * u, accentFill);
        canvas.drawLine(
          Offset(cx, cy + 7.5 * u),
          Offset(cx, cy + 11.5 * u),
          accentStroke,
        );

      case SpecimenGlyph.dawnHorizon:
        canvas.drawLine(
          Offset(cx - 11 * u, cy + 4.5 * u),
          Offset(cx + 11 * u, cy + 4.5 * u),
          stroke,
        );
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx, cy + 4.5 * u),
            width: 12 * u,
            height: 12 * u,
          ),
          math.pi,
          math.pi,
          false,
          accentStroke,
        );
        for (final a in const [-2.35, -1.57, -0.78]) {
          canvas.drawLine(
            Offset(cx + math.cos(a) * 8.2 * u, cy + 4.5 * u + math.sin(a) * 8.2 * u),
            Offset(cx + math.cos(a) * 11 * u, cy + 4.5 * u + math.sin(a) * 11 * u),
            stroke,
          );
        }

      case SpecimenGlyph.teacup:
        final cup = Path()
          ..moveTo(cx - 8 * u, cy - 1 * u)
          ..lineTo(cx + 7 * u, cy - 1 * u)
          ..quadraticBezierTo(cx + 6.5 * u, cy + 8.5 * u, cx - 0.5 * u, cy + 8.5 * u)
          ..quadraticBezierTo(cx - 7.5 * u, cy + 8.5 * u, cx - 8 * u, cy - 1 * u);
        canvas.drawPath(cup, stroke);
        canvas.drawArc(
          Rect.fromLTWH(cx + 6.5 * u, cy + 0.5 * u, 4.5 * u, 5 * u),
          -math.pi / 2,
          math.pi,
          false,
          stroke,
        );
        final steam = Path()
          ..moveTo(cx - 2.5 * u, cy - 4 * u)
          ..quadraticBezierTo(cx - 4 * u, cy - 7 * u, cx - 2 * u, cy - 10 * u)
          ..moveTo(cx + 2 * u, cy - 4 * u)
          ..quadraticBezierTo(cx + 0.5 * u, cy - 7 * u, cx + 2.5 * u, cy - 10 * u);
        canvas.drawPath(steam, accentStroke);

      case SpecimenGlyph.duskWindow:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 16 * u, height: 20 * u),
            Radius.circular(8 * u),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(cx, cy - 10 * u),
          Offset(cx, cy + 10 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 8 * u, cy + 1 * u),
          Offset(cx + 8 * u, cy + 1 * u),
          accentStroke,
        );

      case SpecimenGlyph.hourglass:
        final p = Path()
          ..moveTo(cx - 7 * u, cy - 9.5 * u)
          ..lineTo(cx + 7 * u, cy - 9.5 * u)
          ..lineTo(cx - 7 * u, cy + 9.5 * u)
          ..lineTo(cx + 7 * u, cy + 9.5 * u)
          ..close();
        canvas.drawPath(p, stroke);
        canvas.drawCircle(Offset(cx, cy + 5.5 * u), 1.6 * u, accentFill);

      case SpecimenGlyph.sparkStream:
        final star = Path()
          ..moveTo(cx, cy - 10 * u)
          ..quadraticBezierTo(cx, cy, cx + 10 * u, cy)
          ..quadraticBezierTo(cx, cy, cx, cy + 10 * u)
          ..quadraticBezierTo(cx, cy, cx - 10 * u, cy)
          ..quadraticBezierTo(cx, cy, cx, cy - 10 * u);
        canvas.drawPath(star, accentStroke);

      case SpecimenGlyph.compass:
        canvas.drawCircle(c, 10.5 * u, stroke);
        final needle = Path()
          ..moveTo(cx + 4.5 * u, cy - 4.5 * u)
          ..lineTo(cx + 1.5 * u, cy + 1.5 * u)
          ..lineTo(cx - 4.5 * u, cy + 4.5 * u)
          ..lineTo(cx - 1.5 * u, cy - 1.5 * u)
          ..close();
        canvas.drawPath(needle, accentStroke);

      case SpecimenGlyph.waves:
        for (final dy in const [-4.5, 0.0, 4.5]) {
          final w = Path()
            ..moveTo(cx - 10 * u, cy + dy * u)
            ..quadraticBezierTo(
              cx - 5 * u,
              cy + (dy - 3) * u,
              cx,
              cy + dy * u,
            )
            ..quadraticBezierTo(
              cx + 5 * u,
              cy + (dy + 3) * u,
              cx + 10 * u,
              cy + dy * u,
            );
          canvas.drawPath(w, dy == 0 ? accentStroke : stroke);
        }

      case SpecimenGlyph.chatterDots:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy - 1 * u), width: 18 * u, height: 13 * u),
            Radius.circular(6.5 * u),
          ),
          stroke,
        );
        for (final dx in const [-4.0, 0.0, 4.0]) {
          canvas.drawCircle(
            Offset(cx + dx * u, cy - 1 * u),
            1.3 * u,
            accentFill,
          );
        }

      case SpecimenGlyph.soundWave:
        const heights = [4.0, 9.0, 14.0, 8.0, 5.0];
        for (var i = 0; i < heights.length; i++) {
          final x = cx + (i - 2) * 4.2 * u;
          final half = heights[i] * 0.5 * u;
          canvas.drawLine(
            Offset(x, cy - half),
            Offset(x, cy + half),
            i == 2 ? accentStroke : stroke,
          );
        }

      case SpecimenGlyph.weekendChair:
        final p = Path()
          ..moveTo(cx - 8 * u, cy - 5 * u)
          ..quadraticBezierTo(cx - 6 * u, cy + 3 * u, cx + 6 * u, cy + 3 * u)
          ..lineTo(cx + 9 * u, cy + 7 * u);
        canvas.drawPath(p, accentStroke);
        canvas.drawLine(
          Offset(cx - 5 * u, cy + 3 * u),
          Offset(cx - 7 * u, cy + 9 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx + 4 * u, cy + 3 * u),
          Offset(cx + 5 * u, cy + 9 * u),
          stroke,
        );

      case SpecimenGlyph.paperweight:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy + 3 * u), width: 20 * u, height: 8 * u),
            Radius.circular(3.5 * u),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 6 * u, cy + 3 * u),
          Offset(cx + 6 * u, cy + 3 * u),
          accentStroke,
        );

      case SpecimenGlyph.inkStick:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 10 * u, height: 21 * u),
            Radius.circular(2 * u),
          ),
          stroke,
        );
        canvas.drawRect(
          Rect.fromCenter(center: Offset(cx, cy - 2 * u), width: 4.5 * u, height: 8 * u),
          accentStroke,
        );

      case SpecimenGlyph.brassScissors:
        canvas.drawLine(
          Offset(cx - 9 * u, cy + 8 * u),
          Offset(cx + 9 * u, cy - 8 * u),
          accentStroke,
        );
        canvas.drawCircle(Offset(cx - 6 * u, cy + 5.5 * u), 3 * u, stroke);

      case SpecimenGlyph.magnifier:
        canvas.drawCircle(Offset(cx - 2 * u, cy - 2 * u), 7 * u, accentStroke);
        canvas.drawLine(
          Offset(cx + 3 * u, cy + 3 * u),
          Offset(cx + 9.5 * u, cy + 9.5 * u),
          stroke,
        );

      case SpecimenGlyph.tweezers:
        final p = Path()
          ..moveTo(cx - 6 * u, cy + 9 * u)
          ..quadraticBezierTo(cx, cy - 9 * u, cx + 1 * u, cy - 10 * u)
          ..quadraticBezierTo(cx + 2 * u, cy - 9 * u, cx + 6 * u, cy + 9 * u);
        canvas.drawPath(p, accentStroke);

      case SpecimenGlyph.scrollPaper:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 19 * u, height: 13 * u),
            Radius.circular(2.5 * u),
          ),
          stroke,
        );
        canvas.drawCircle(Offset(cx - 9.5 * u, cy), 2.2 * u, accentFill);
        canvas.drawCircle(Offset(cx + 9.5 * u, cy), 2.2 * u, accentFill);

      case SpecimenGlyph.waxSeal:
        canvas.drawCircle(c, 9.5 * u, accentStroke);
        canvas.drawCircle(c, 5.5 * u, stroke);
        canvas.drawCircle(c, 2 * u, accentFill);

      case SpecimenGlyph.inkDrop:
        final drop = Path()
          ..moveTo(cx, cy - 10 * u)
          ..quadraticBezierTo(cx + 8 * u, cy + 1 * u, cx, cy + 9.5 * u)
          ..quadraticBezierTo(cx - 8 * u, cy + 1 * u, cx, cy - 10 * u);
        canvas.drawPath(drop, accentStroke);

      case SpecimenGlyph.echoRings:
        canvas.drawCircle(c, 3.2 * u, accentFill);
        canvas.drawCircle(c, 6.8 * u, accentStroke);
        canvas.drawCircle(c, 10.6 * u, stroke);

      case SpecimenGlyph.quillLine:
        final q = Path()
          ..moveTo(cx - 8 * u, cy + 9 * u)
          ..quadraticBezierTo(cx - 2 * u, cy - 2 * u, cx + 8 * u, cy - 9 * u)
          ..quadraticBezierTo(cx + 5 * u, cy + 3 * u, cx - 8 * u, cy + 9 * u);
        canvas.drawPath(q, accentStroke);

      case SpecimenGlyph.chopSeal:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 18 * u, height: 18 * u),
            Radius.circular(3 * u),
          ),
          accentStroke,
        );
        canvas.drawLine(
          Offset(cx - 4.5 * u, cy - 4.5 * u),
          Offset(cx + 4.5 * u, cy - 4.5 * u),
          accentStroke,
        );
        canvas.drawLine(
          Offset(cx, cy - 4.5 * u),
          Offset(cx, cy + 5 * u),
          accentStroke,
        );
        canvas.drawLine(
          Offset(cx - 5 * u, cy + 5 * u),
          Offset(cx + 5 * u, cy + 5 * u),
          accentStroke,
        );

      case SpecimenGlyph.windSwirl:
        final w1 = Path()
          ..moveTo(cx - 10 * u, cy - 3 * u)
          ..lineTo(cx + 5 * u, cy - 3 * u)
          ..arcToPoint(
            Offset(cx + 5 * u, cy - 8.5 * u),
            radius: Radius.circular(2.8 * u),
            clockwise: false,
          );
        final w2 = Path()
          ..moveTo(cx - 8 * u, cy + 3 * u)
          ..lineTo(cx + 7 * u, cy + 3 * u)
          ..arcToPoint(
            Offset(cx + 7 * u, cy + 8.5 * u),
            radius: Radius.circular(2.8 * u),
            clockwise: true,
          );
        canvas.drawPath(w1, accentStroke);
        canvas.drawPath(w2, stroke);

      case SpecimenGlyph.marginNote:
        canvas.drawLine(
          Offset(cx - 9 * u, cy - 6 * u),
          Offset(cx + 9 * u, cy - 6 * u),
          accentStroke,
        );
        canvas.drawLine(
          Offset(cx - 9 * u, cy + 1 * u),
          Offset(cx + 9 * u, cy + 1 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 9 * u, cy + 6 * u),
          Offset(cx + 3 * u, cy + 6 * u),
          stroke,
        );

      case SpecimenGlyph.bookbindStitch:
        canvas.drawLine(
          Offset(cx - 4 * u, cy - 10 * u),
          Offset(cx - 4 * u, cy + 10 * u),
          stroke,
        );
        for (final dy in const [-6.0, -2.0, 2.0, 6.0]) {
          canvas.drawLine(
            Offset(cx - 4 * u, cy + dy * u),
            Offset(cx + 6 * u, cy + dy * u),
            accentStroke,
          );
          canvas.drawCircle(Offset(cx - 4 * u, cy + dy * u), 1.3 * u, fill);
        }

      case SpecimenGlyph.darkPaper:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 16 * u, height: 20 * u),
            Radius.circular(2.5 * u),
          ),
          Paint()
            ..color = color.withValues(alpha: unlocked ? 0.22 : 0.08)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 16 * u, height: 20 * u),
            Radius.circular(2.5 * u),
          ),
          stroke,
        );
        canvas.drawCircle(Offset(cx + 2 * u, cy - 3 * u), 2.5 * u, accentFill);

      case SpecimenGlyph.lightPaper:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 16 * u, height: 20 * u),
            Radius.circular(2.5 * u),
          ),
          stroke,
        );
        canvas.drawCircle(Offset(cx, cy - 2 * u), 3.2 * u, accentStroke);

      case SpecimenGlyph.dualInk:
        canvas.drawCircle(c, 10 * u, stroke);
        final half = Path()
          ..addArc(
            Rect.fromCircle(center: c, radius: 10 * u),
            -math.pi / 2,
            math.pi,
          )
          ..close();
        canvas.drawPath(half, accentFill);

      case SpecimenGlyph.keyhole:
        canvas.drawCircle(Offset(cx, cy - 3 * u), 4.2 * u, accentStroke);
        final slot = Path()
          ..moveTo(cx - 2 * u, cy + 1 * u)
          ..lineTo(cx - 3.5 * u, cy + 9.5 * u)
          ..lineTo(cx + 3.5 * u, cy + 9.5 * u)
          ..lineTo(cx + 2 * u, cy + 1 * u);
        canvas.drawPath(slot, stroke);

      case SpecimenGlyph.clockMirror:
        canvas.drawCircle(c, 10 * u, stroke);
        canvas.drawLine(
          Offset(cx - 5 * u, cy),
          Offset(cx + 5 * u, cy),
          accentStroke,
        );
        canvas.drawCircle(c, 1.8 * u, accentFill);

      case SpecimenGlyph.quietEye:
        final eye = Path()
          ..moveTo(cx - 11 * u, cy)
          ..quadraticBezierTo(cx, cy - 8 * u, cx + 11 * u, cy)
          ..quadraticBezierTo(cx, cy + 8 * u, cx - 11 * u, cy);
        canvas.drawPath(eye, stroke);
        canvas.drawCircle(c, 3 * u, accentFill);

      case SpecimenGlyph.cabinetStar:
        for (var i = 0; i < 6; i++) {
          final a = -math.pi / 2 + i * math.pi / 3;
          canvas.drawLine(
            c,
            Offset(cx + math.cos(a) * 10 * u, cy + math.sin(a) * 10 * u),
            i.isEven ? accentStroke : stroke,
          );
        }
        canvas.drawCircle(c, 3 * u, accentFill);

      case SpecimenGlyph.flipSlip:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 15 * u, height: 20 * u),
            Radius.circular(2.5 * u),
          ),
          stroke,
        );
        final fold = Path()
          ..moveTo(cx + 1.5 * u, cy - 10 * u)
          ..lineTo(cx + 1.5 * u, cy - 4 * u)
          ..lineTo(cx + 7.5 * u, cy - 4 * u);
        canvas.drawPath(fold, accentStroke);

      case SpecimenGlyph.paperCrane:
        final crane = Path()
          ..moveTo(cx - 10 * u, cy + 2 * u)
          ..lineTo(cx - 1 * u, cy - 7 * u)
          ..lineTo(cx + 10 * u, cy - 3 * u)
          ..lineTo(cx + 1 * u, cy + 7 * u)
          ..close();
        canvas.drawPath(crane, accentStroke);
        canvas.drawLine(
          Offset(cx - 1 * u, cy - 7 * u),
          Offset(cx + 1 * u, cy + 7 * u),
          stroke,
        );

      case SpecimenGlyph.curatorLens:
        canvas.drawRect(
          Rect.fromCenter(center: c, width: 17 * u, height: 17 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx, cy - 8.5 * u),
          Offset(cx, cy + 8.5 * u),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - 8.5 * u, cy),
          Offset(cx + 8.5 * u, cy),
          stroke,
        );
        canvas.drawCircle(Offset(cx + 4.2 * u, cy - 4.2 * u), 2 * u, accentFill);

      case SpecimenGlyph.dayNightArc:
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: 9.5 * u),
          math.pi,
          math.pi,
          false,
          accentStroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: 9.5 * u),
          0,
          math.pi,
          false,
          stroke,
        );
        canvas.drawCircle(Offset(cx, cy - 4.2 * u), 2.2 * u, accentFill);
        canvas.drawCircle(Offset(cx, cy + 4.2 * u), 2.0 * u, stroke);

      case SpecimenGlyph.solarWheel:
        canvas.drawCircle(c, 10.5 * u, stroke);
        canvas.drawCircle(c, 5.5 * u, accentStroke);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(
            Offset(cx + math.cos(a) * 5.5 * u, cy + math.sin(a) * 5.5 * u),
            Offset(cx + math.cos(a) * 10.5 * u, cy + math.sin(a) * 10.5 * u),
            stroke,
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant SpecimenGlyphPainter oldDelegate) {
    return oldDelegate.def.id != def.id ||
        oldDelegate.color != color ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.unlocked != unlocked;
  }
}

/// Delicate vermilion ink chop seal stamped on the profile card.
class VermilionChopSeal extends StatelessWidget {
  const VermilionChopSeal({
    super.key,
    required this.character,
    required this.color,
    this.size = 24,
  });

  final String character;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyph = character.trim().isEmpty ? '印' : character.trim()[0];
    return Transform.rotate(
      angle: -0.09,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: 0.85), width: 1.25),
          color: color.withValues(alpha: 0.08),
        ),
        alignment: Alignment.center,
        child: Text(
          glyph,
          style: TextStyle(
            fontSize: size * 0.54,
            fontWeight: FontWeight.w700,
            height: 1.0,
            color: color.withValues(alpha: 0.92),
          ),
        ),
      ),
    );
  }
}

/// Subtle, non-intrusive seasonal particle layer.
/// Barely visible at rest; blooms gracefully during a summoned seasonal gust.
class SeasonalDriftOverlay extends StatefulWidget {
  const SeasonalDriftOverlay({
    super.key,
    required this.season,
    required this.gustCounter,
  });

  final SeasonKind season;
  final int gustCounter;

  @override
  State<SeasonalDriftOverlay> createState() => _SeasonalDriftOverlayState();
}

class _SeasonalDriftOverlayState extends State<SeasonalDriftOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _ambient;
  late final AnimationController _gust;
  late final List<_DriftParticle> _particles;

  @override
  void initState() {
    super.initState();
    _ambient = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();
    _gust = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
    final rng = math.Random(202604);
    _particles = List.generate(30, (i) {
      return _DriftParticle(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        speed: 0.45 + rng.nextDouble() * 0.85,
        size: 1.6 + rng.nextDouble() * 3.0,
        phase: rng.nextDouble() * math.pi * 2,
        drift: (rng.nextDouble() - 0.5) * 0.16,
        gustOnly: i >= 12,
      );
    });
  }

  @override
  void didUpdateWidget(covariant SeasonalDriftOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.gustCounter != oldWidget.gustCounter && widget.gustCounter > 0) {
      _gust.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ambient.dispose();
    _gust.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SeasonPalette.of(widget.season, isDark);

    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_ambient, _gust]),
          builder: (context, _) {
            final gustStrength = _gust.isAnimating
                ? math.sin(_gust.value * math.pi)
                : 0.0;
            return CustomPaint(
              painter: _SeasonalDriftPainter(
                season: widget.season,
                color: palette.particle,
                progress: _ambient.value,
                gust: gustStrength,
                particles: _particles,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _DriftParticle {
  const _DriftParticle({
    required this.x,
    required this.y,
    required this.speed,
    required this.size,
    required this.phase,
    required this.drift,
    required this.gustOnly,
  });

  final double x;
  final double y;
  final double speed;
  final double size;
  final double phase;
  final double drift;
  final bool gustOnly;
}

class _SeasonalDriftPainter extends CustomPainter {
  const _SeasonalDriftPainter({
    required this.season,
    required this.color,
    required this.progress,
    required this.gust,
    required this.particles,
  });

  final SeasonKind season;
  final Color color;
  final double progress;
  final double gust;
  final List<_DriftParticle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress * math.pi * 2;

    for (final p in particles) {
      if (p.gustOnly && gust <= 0.01) continue;
      final baseAlpha = p.gustOnly
          ? (0.48 * gust)
          : (0.14 + 0.30 * gust);
      final paint = Paint()
        ..color = color.withValues(alpha: baseAlpha.clamp(0.0, 0.72));

      final windShift = gust * 0.28 * p.speed;
      final px =
          ((p.x +
                  progress * p.drift * 2.0 +
                  windShift +
                  math.sin(t + p.phase) * 0.022) %
              1.0) *
          size.width;
      final py =
          ((p.y + progress * p.speed * (season == SeasonKind.summer ? -0.35 : 0.85)) %
              1.0) *
          size.height;

      switch (season) {
        case SeasonKind.spring:
          // Delicate drifting petal oval
          canvas.save();
          canvas.translate(px, py);
          canvas.rotate(t * 0.8 + p.phase);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.size * 1.9,
              height: p.size * 0.95,
            ),
            paint,
          );
          canvas.restore();

        case SeasonKind.summer:
          // Soft breathing firefly glow
          final pulse = 0.45 + 0.55 * math.sin(t * 2.0 + p.phase).abs();
          canvas.drawCircle(
            Offset(px, py),
            p.size * 0.85,
            paint..color = color.withValues(alpha: (baseAlpha * pulse).clamp(0.0, 0.75)),
          );

        case SeasonKind.autumn:
          // Miniature tumbling ginkgo diamond/leaf
          canvas.save();
          canvas.translate(px, py);
          canvas.rotate(t * 0.7 + p.phase);
          final r = p.size * 1.15;
          final leaf = Path()
            ..moveTo(0, -r)
            ..quadraticBezierTo(r * 1.2, 0, 0, r)
            ..quadraticBezierTo(-r * 1.2, 0, 0, -r);
          canvas.drawPath(leaf, paint);
          canvas.restore();

        case SeasonKind.winter:
          // Quiet snow speck
          canvas.drawCircle(Offset(px, py), p.size * 0.72, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SeasonalDriftPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.gust != gust ||
        oldDelegate.season != season ||
        oldDelegate.color != color;
  }
}
