import 'dart:math' as math;

/// Kinds of sheets that can stack on the Wepseed Windows desk.
enum DeskSheetKind { article, source, comments, list }

enum DeskSheetMode { open, spine, edge, under }

/// Computed placement for one sheet on the desk.
class DeskPlacement {
  const DeskPlacement({
    required this.x,
    required this.y,
    required this.w,
    required this.clip,
    required this.tail,
    required this.sink,
    required this.mode,
  });

  final double x;
  final double y;

  /// Full content width of the sheet — kept stable while stacking so text never reflows.
  final double w;

  /// Visible clipped width on the desk.
  final double clip;

  /// Amount of right edge overlapped by the next open sheet.
  final double tail;

  /// How many sheets sit above this one (drives shade depth).
  final int sink;
  final DeskSheetMode mode;
}

class DeskBasePlacement {
  const DeskBasePlacement({
    required this.x,
    required this.y,
    required this.clip,
    required this.sink,
  });

  final double x;
  final double y;
  final double clip;
  final int sink;
}

class DeskPlan {
  const DeskPlan({required this.base, required this.sheets});

  /// Null when the base layer is currently open/focused.
  final DeskBasePlacement? base;
  final List<DeskPlacement> sheets;
}

const double kDeskSpine = 48;
const double kDeskNarrow = 760;

/// Exposed desk strip above the paper sheets (also hosts quiet window controls).
const double kDeskTop = 24;

/// Narrow sliver of desk visible on both sides of the base sheet.
const double kDeskSliver = 12;

const double _kGutter = 20;
const double _kOverlap = 22;
const double _kStep = 8;
const double _kTuck = 40;

double _idealWidth(DeskSheetKind kind, double width) {
  return switch (kind) {
    DeskSheetKind.article => (width * 0.56).clamp(680.0, 860.0),
    DeskSheetKind.source => (width * 0.50).clamp(620.0, 760.0),
    DeskSheetKind.comments || DeskSheetKind.list =>
      (width * 0.34).clamp(400.0, 500.0),
  };
}

/// Computes exact sliding-pane coordinates for the current sheet stack.
///
/// The focused sheet is always open; when room permits, adjacent sheets stay
/// open side-by-side with a slight physical overlap, while deeper sheets tuck
/// neatly behind as 48px vertical spines.
DeskPlan layoutDesk(List<DeskSheetKind> kinds, int focus, double width) {
  final n = kinds.length;
  final widths = [for (final k in kinds) _idealWidth(k, width).roundToDouble()];

  // Narrow window: fall back to single-pane stack just like Android.
  if (width < kDeskNarrow) {
    return DeskPlan(
      base: null,
      sheets: [
        for (var i = 0; i < n; i++)
          () {
            final level = i + 1;
            if (level == focus) {
              return DeskPlacement(
                x: 0,
                y: 0,
                w: width,
                clip: width,
                tail: 0,
                sink: 0,
                mode: DeskSheetMode.open,
              );
            }
            if (level < focus) {
              return DeskPlacement(
                x: (-width * 0.24).roundToDouble(),
                y: 0,
                w: width,
                clip: width,
                tail: 0,
                sink: 0,
                mode: DeskSheetMode.under,
              );
            }
            return DeskPlacement(
              x: width + 24,
              y: 0,
              w: width,
              clip: width,
              tail: 0,
              sink: 0,
              mode: DeskSheetMode.edge,
            );
          }(),
      ],
    );
  }

  DeskPlacement onEdge(int i, double w) => DeskPlacement(
    x: width - kDeskSpine * (n - i),
    y: _kStep * (n - 1 - i),
    w: w,
    clip: w,
    tail: 0,
    sink: 0,
    mode: DeskSheetMode.edge,
  );

  if (focus <= 0 || n == 0) {
    return DeskPlan(
      base: null,
      sheets: [for (var i = 0; i < n; i++) onEdge(i, widths[i])],
    );
  }

  final f = (focus - 1).clamp(0, n - 1);
  var lo = f;
  var hi = f;

  double room(int a, int b) =>
      width -
      _kGutter * 2 -
      kDeskSpine * (a + 1) -
      kDeskSpine * (n - 1 - b) -
      (b < n - 1 ? 14 : 0);

  widths[f] = math.min(widths[f], math.max(320.0, room(f, f)));
  var total = widths[f];

  while (true) {
    if (hi + 1 < n && total + widths[hi + 1] - _kOverlap <= room(lo, hi + 1)) {
      hi += 1;
      total += widths[hi] - _kOverlap;
    } else if (lo > 0 &&
        total + widths[lo - 1] - _kOverlap <= room(lo - 1, hi)) {
      lo -= 1;
      total += widths[lo] - _kOverlap;
    } else {
      break;
    }
  }

  if (lo == hi && total < 560) {
    widths[f] = math.min(560.0, math.max(widths[f], room(f, f)));
    total = widths[f];
  }

  final minX = _kGutter + kDeskSpine * (lo + 1);
  final maxX =
      width - _kGutter - kDeskSpine * (n - 1 - hi) - (hi < n - 1 ? 14 : 0) - total;
  final x0 = ((width - total) / 2)
      .clamp(minX, math.max(minX, maxX))
      .roundToDouble();

  double behind(int layers) =>
      math.max(kDeskSpine, kDeskSpine * layers + widths[lo] - _kTuck);

  var cursor = x0;
  final sheets = <DeskPlacement>[];
  for (var i = 0; i < n; i++) {
    final w = widths[i];
    if (i < lo) {
      final layers = lo - i;
      sheets.add(
        DeskPlacement(
          x: x0 - kDeskSpine * layers,
          y: _kStep * (hi - i),
          w: w,
          clip: math.min(w, behind(layers)),
          tail: 0,
          sink: layers,
          mode: DeskSheetMode.spine,
        ),
      );
    } else if (i > hi) {
      sheets.add(onEdge(i, w));
    } else {
      final x = cursor;
      cursor += w - _kOverlap;
      sheets.add(
        DeskPlacement(
          x: x,
          y: _kStep * (hi - i),
          w: w,
          clip: w,
          tail: i < hi ? _kOverlap : 0,
          sink: 0,
          mode: DeskSheetMode.open,
        ),
      );
    }
  }

  final layers = lo + 1;
  return DeskPlan(
    base: DeskBasePlacement(
      x: x0 - kDeskSpine * layers,
      y: _kStep * (hi + 1),
      clip: behind(layers),
      sink: layers,
    ),
    sheets: sheets,
  );
}
