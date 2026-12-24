// Shared drawing helpers for the controls.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

Paint glowPaint(Color c, double width, {double blur = 6, double alpha = 0.8}) =>
    Paint()
      ..color = c.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, blur);

Paint strokePaint(Color c, double width, {StrokeCap cap = StrokeCap.round}) =>
    Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = cap;

Paint fillPaint(Color c) => Paint()..color = c;

/// A dot of a control (a cap, a handle, a ball): white, with a ring of the accent and a glow.
void drawCap(
  Canvas canvas,
  Offset at,
  Color accent, {
  double radius = 11,
  double ring = 3,
  bool hot = false,
}) {
  canvas.drawCircle(
    at,
    radius + 3,
    Paint()
      ..color = accent.withValues(alpha: hot ? 0.75 : 0.5)
      ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, hot ? 10 : 7),
  );
  canvas.drawCircle(at, radius, fillPaint(const Color(0xFFF2F2F5)));
  canvas.drawCircle(at, radius - ring / 2, strokePaint(accent, ring));
}

double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// A fill gradient for what a fader has filled: brighter at the edge.
Shader fillShader(Rect r, Color a, bool vertical) => ui.Gradient.linear(
  vertical ? r.bottomCenter : r.centerLeft,
  vertical ? r.topCenter : r.centerRight,
  [a.withValues(alpha: 0.10), a.withValues(alpha: 0.46)],
);
