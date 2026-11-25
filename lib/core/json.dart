// Small helpers to read JSON the way the desktop application's C++ side does: a wrong type gives the fallback, never an exception.
import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

double numOf(Object? v, double fallback) =>
    v is num && v.isFinite ? v.toDouble() : fallback;

int intOf(Object? v, int fallback) =>
    v is num && v.isFinite ? v.truncate() : fallback;

bool boolOf(Object? v, bool fallback) => v is bool ? v : fallback;

String strOf(Object? v, [String fallback = '']) => v is String ? v : fallback;

/// Ids are written as decimal strings in `.oscqontrol` files (64 bit in C++).
int idOf(Object? v) {
  if (v is String) return int.tryParse(v) ?? 0;
  if (v is num && v.isFinite) return v.truncate();
  return 0;
}

Json mapOf(Object? v) =>
    v is Map ? v.map((k, x) => MapEntry('$k', x)) : <String, dynamic>{};

List<dynamic> listOf(Object? v) => v is List ? v : const [];

double clampD(double v, double lo, double hi) =>
    v < lo ? lo : (v > hi ? hi : v);

int clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

/// A number rounded to [digits] decimals, so that 0.1 + 0.2 does not show or travel as 0.30000000000000004.
double tidy(double v, [int digits = 6]) {
  final f = math.pow(10, digits).toDouble();
  return (v * f).roundToDouble() / f;
}
