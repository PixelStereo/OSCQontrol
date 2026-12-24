// How a hand movement becomes a value, and how a value is told: the gesture curve of a slider, the step it snaps to,
// the way a macro maps its own value to the range of each target.
import 'dart:math' as math;

import 'control.dart';
import 'json.dart';

/// Where a value is on the tile (0..1), through the tile's gesture curve.
double toPos(Control c, double v) {
  final span = c.max - c.min;
  if (span == 0) return 0;
  return math
      .pow(clampD((v - c.min) / span, 0, 1), 1 / (c.curve == 0 ? 1 : c.curve))
      .toDouble();
}

/// The value a position on the tile (0..1) gives: through the curve, snapped to the step, within the range.
double fromPos(Control c, double p) {
  var v =
      c.min +
      (c.max - c.min) * math.pow(clampD(p, 0, 1), c.curve == 0 ? 1 : c.curve);
  final st = c.step <= 0 ? 0.01 : c.step;
  v = ((v - c.min) / st).roundToDouble() * st + c.min;
  return clampD(tidy(v), math.min(c.min, c.max), math.max(c.min, c.max));
}

/// A number as the tile shows it: as many decimals as its step needs, and its unit.
String fmtValue(Control c, double v) => fmtNumber(v, c.step, c.unit);

String fmtNumber(double v, double step, [String unit = '']) {
  return v.toStringAsFixed(stepDecimals(step)) + unit;
}

/// The decimals a value needs to be written on its step.
int stepDecimals(double step) {
  final st = step <= 0 ? 0.01 : step;
  return st >= 1 ? 0 : math.min(4, (-math.log(st) / math.ln10).ceil());
}

/// A number with a few decimals at most, for the inspector.
String shortNumber(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e9) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(3);
  return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// A macro's value (in the control's own range) as the target takes it: 0..1 through the target's curve, then its own range.
double targetValue(Target t, double u, {bool integer = false}) {
  final shaped = math
      .pow(clampD(u, 0, 1), t.curve <= 0 ? 1 : t.curve)
      .toDouble();
  final v = t.outMin + (t.outMax - t.outMin) * shaped;
  return integer ? v.roundToDouble() : v;
}

/// The inverse: where a target's value is on 0..1 of the control (for the feedback).
double targetUnit(Target t, double v) {
  final span = t.outMax - t.outMin;
  if (span == 0) return 0;
  final shaped = clampD((v - t.outMin) / span, 0, 1);
  return math.pow(shaped, 1 / (t.curve <= 0 ? 1 : t.curve)).toDouble();
}

/// 0..1 of the control's range.
double unitOf(Control c, double v) {
  final span = c.max - c.min;
  return span == 0 ? 0 : clampD((v - c.min) / span, 0, 1);
}

double fromUnit(Control c, double u) =>
    c.min + clampD(u, 0, 1) * (c.max - c.min);

String rgbToHex(List<double> rgb) {
  String h(double v) =>
      (clampD(v, 0, 1) * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${h(rgb[0])}${h(rgb[1])}${h(rgb[2])}';
}

List<double>? hexToRgb(String hex) {
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return [
    for (var i = 0; i < 3; i++)
      int.parse(hex.substring(1 + i * 2, 3 + i * 2), radix: 16) / 255.0,
  ];
}
