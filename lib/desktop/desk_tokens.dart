import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Visual tokens for the Windows desk and stacked magazine paper sheets.
/// Derived directly from wepseed-windows-design-preview.
@immutable
class DeskTokens {
  const DeskTokens({
    required this.desk,
    required this.deskLit,
    required this.deskDim,
    required this.rim,
    required this.rimTop,
    required this.canvas,
    required this.paper,
    required this.shade,
    required this.cut,
    required this.cutFace,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.hair,
    required this.drop,
    required this.glassEdge,
    required this.glassRim,
    required this.castNear,
    required this.castMid,
    required this.castFar,
    required this.faint,
  });

  final Color desk;
  final Color deskLit;
  final Color deskDim;
  final Color rim;
  final Color rimTop;
  final Color canvas;
  final Color paper;
  final Color shade;
  final Color cut;
  final Color cutFace;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color hair;
  final Color drop;
  final Color glassEdge;
  final Color glassRim;
  final Color castNear;
  final Color castMid;
  final Color castFar;
  final double faint;

  /// Paper sliding easing: cubic-bezier(0.22, 0.82, 0.2, 1).
  static const Curve paperEase = Cubic(0.22, 0.82, 0.2, 1.0);
  static const Duration paperDuration = Duration(milliseconds: 620);

  static const light = DeskTokens(
    desk: Color(0xFFE6E6E7),
    deskLit: Color(0x5CFFFFFF),
    deskDim: Color(0x0F141418),
    rim: Color(0x73FFFFFF),
    rimTop: Color(0xE6FFFFFF),
    canvas: Color(0xFFFAFAFA),
    paper: Color(0xFFFFFFFF),
    shade: Color(0xFFD6D6D9),
    cut: Color(0xFFFFFFFF),
    cutFace: Color(0x08000000),
    ink: Color(0xFF0F0F0F),
    ink2: Color(0xFF737373),
    ink3: Color(0xFFA3A3A3),
    hair: Color(0x12000000),
    drop: Color(0x0E000000),
    glassEdge: Color(0xE6FFFFFF),
    glassRim: Color(0x12000000),
    castNear: Color(0x1718181C),
    castMid: Color(0x0E18181C),
    castFar: Color(0x1618181C),
    faint: 0.10,
  );

  static const dark = DeskTokens(
    desk: Color(0xFF151516),
    deskLit: Color(0x09FFFFFF),
    deskDim: Color(0x3D000000),
    rim: Color(0x0DFFFFFF),
    rimTop: Color(0x21FFFFFF),
    canvas: Color(0xFF1D1D1E),
    paper: Color(0xFF202021),
    shade: Color(0xFF131314),
    cut: Color(0x26FFFFFF),
    cutFace: Color(0x05FFFFFF),
    ink: Color(0xFFF5F5F5),
    ink2: Color(0xFFC4C4C4),
    ink3: Color(0xFF9A9A9A),
    hair: Color(0x14FFFFFF),
    drop: Color(0x1FFFFFFF),
    glassEdge: Color(0x29FFFFFF),
    glassRim: Color(0x66000000),
    castNear: Color(0x5C000000),
    castMid: Color(0x38000000),
    castFar: Color(0x4D000000),
    faint: 0.14,
  );

  static DeskTokens of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// How much a buried sheet dims toward [shade]: first layer most noticeable,
  /// deeper layers taper off gently.
  Color sheetSurface({required bool isBase, required int sink}) {
    final face = isBase ? canvas : paper;
    if (sink <= 0) return face;
    final t = 0.46 * (1 - math.pow(0.55, sink));
    return Color.lerp(face, shade, t.clamp(0.0, 1.0))!;
  }

  List<BoxShadow> sheetShadows({required bool isBase}) {
    if (isBase) {
      return [
        BoxShadow(
          color: castNear,
          offset: const Offset(-1, 1),
          blurRadius: 3,
          spreadRadius: -1,
        ),
        BoxShadow(
          color: castMid,
          offset: const Offset(-4, 6),
          blurRadius: 18,
          spreadRadius: -6,
        ),
      ];
    }
    return [
      BoxShadow(
        color: castNear,
        offset: const Offset(-1, 1),
        blurRadius: 4,
        spreadRadius: -1,
      ),
      BoxShadow(
        color: castMid,
        offset: const Offset(-10, 4),
        blurRadius: 28,
        spreadRadius: -4,
      ),
      BoxShadow(
        color: castFar,
        offset: const Offset(-40, 30),
        blurRadius: 90,
        spreadRadius: -12,
      ),
    ];
  }
}
