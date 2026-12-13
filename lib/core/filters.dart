// The filters of a tile (the interaction filters of Pixel Stereo): what a slider or a switch sends goes through its stages in their
// order, each on or off. The chain works on the tile's range as 0..1. A stage that moves by itself (Average, Damper, Delay, Hold...)
// goes on after the operator let go: step() is called every frame.
//
// What the filters do, their names, settings and keys, and the curves are pxs-core's (pxs/core/filter/filter.h, through pxs_flutter):
// the same code as the desktop applications. This keeps a tile's stages and how they are saved.
import 'dart:convert';
import 'dart:math' as math;

import 'package:pxs_flutter/pxs_flutter.dart'
    show PxsCurveKey, PxsFilterChain, PxsFilterStage, PxsFilters;

import 'json.dart';

enum FilterKind {
  average('average'),
  weightedAverage('weighted_average'),
  pulseDetection('pulse_detection'),
  attackRelease('attack_release'),
  damper('damper'),
  curve('curve'),
  math('math'),
  clamp('clamp'),
  steps('steps'),
  threshold('threshold'),
  delay('delay'),
  speed('speed'),
  remap('remap'),
  toggle('toggle'),
  envelope('envelope'),
  hold('hold'),
  debounce('debounce'),
  autoReturn('return');

  const FilterKind(this.key);

  /// As saved (pxs-core's key).
  final String key;

  /// pxs-core's number for it.
  int get core => _cores[index];
  static final List<int> _cores = [
    for (final k in values) PxsFilters.fromKey(k.key)!,
  ];

  String get title => PxsFilters.name(core);

  /// "Smoothing", "Shape", "Timing" or "Trigger".
  String get group => PxsFilters.group(core);
  String get about => PxsFilters.about(core);

  static FilterKind? fromKey(String k) {
    for (final f in values) {
      if (f.key == k) return f;
    }
    return null;
  }
}

class FilterSetting {
  const FilterSetting(this.name, this.suffix, this.min, this.max, this.def);
  final String name, suffix;
  final double min, max, def;
}

const kFiltersMax = 8;

/// The settings (a, b, c, d) a filter has, in order.
List<FilterSetting> filterSettings(FilterKind k) => [
  for (var w = 0; w < 4; w++)
    if (PxsFilters.setting(k.core, w) case final s?)
      FilterSetting(s.name, s.suffix, s.min, s.max, s.def),
];

enum MathOp {
  add('add'),
  subtract('subtract'),
  multiply('multiply'),
  divide('divide'),
  modulo('modulo'),
  power('power'),
  min('min'),
  max('max'),
  abs('abs'),
  floor('floor'),
  ceil('ceil'),
  round('round'),
  oneMinus('one_minus');

  const MathOp(this.key);
  final String key;

  /// pxs-core's number for it.
  int get core => _cores[index];
  static final List<int> _cores = [
    for (final o in values) PxsFilters.mathOpFromKey(o.key)!,
  ];

  /// "x + a"…
  String get title => PxsFilters.mathOpName(core);
  bool get usesValue => PxsFilters.mathOpUsesValue(core);

  static MathOp fromKey(String k) =>
      values.firstWhere((o) => o.key == k, orElse: () => MathOp.multiply);
}

double applyMathOp(MathOp op, double x, double a) =>
    PxsFilters.mathOpApply(op.core, x, a);

// ---- the curves of the Curve filter

const kAnimBezier = 6, kAnimHold = 100;

class AnimKey {
  AnimKey({
    this.t = 0,
    this.v = 0,
    this.curve = 0,
    this.inDt = 0,
    this.inDv = 0,
    this.outDt = 0,
    this.outDv = 0,
  });

  double t, v;
  int curve; // towards the next key: an easing (0 linear, 1 in, 2 out, 3 in-out, 4 in cubic, 5 out cubic), kAnimBezier or kAnimHold
  double inDt, inDv, outDt, outDv; // bezier handles, (0, 0): automatic

  bool get hasIn => inDt != 0 || inDv != 0;
  bool get hasOut => outDt != 0 || outDv != 0;

  AnimKey clone() => AnimKey(
    t: t,
    v: v,
    curve: curve,
    inDt: inDt,
    inDv: inDv,
    outDt: outDt,
    outDv: outDv,
  );

  Json toJson() {
    final o = <String, dynamic>{'t': t, 'v': v, 'curve': curve};
    if (hasIn) o['in'] = [inDt, inDv];
    if (hasOut) o['out'] = [outDt, outDv];
    return o;
  }

  static AnimKey fromJson(Json o) {
    final i = listOf(o['in']), out = listOf(o['out']);
    return AnimKey(
      t: clampD(numOf(o['t'], 0), 0, 1),
      v: numOf(o['v'], 0),
      curve: intOf(o['curve'], 0),
      inDt: numOf(i.isNotEmpty ? i[0] : null, 0),
      inDv: numOf(i.length > 1 ? i[1] : null, 0),
      outDt: numOf(out.isNotEmpty ? out[0] : null, 0),
      outDv: numOf(out.length > 1 ? out[1] : null, 0),
    );
  }
}

PxsCurveKey _coreKey(AnimKey k) => PxsCurveKey(
  k.t,
  k.v,
  curve: k.curve,
  inDt: k.inDt,
  inDv: k.inDv,
  outDt: k.outDt,
  outDv: k.outDv,
);

/// The value of a keyed curve at [position] (0..1), as pxs-core computes it; null: no keys.
double? curveValueAt(List<AnimKey> keys, double position) =>
    PxsFilters.curveAt([for (final k in keys) _coreKey(k)], position);

List<AnimKey> straightCurve() => [AnimKey(t: 0, v: 0), AnimKey(t: 1, v: 1)];

/// The usual curves, as presets for the Curve filter.
List<(String, List<AnimKey>)> curvePresets() => [
  ('Linear', [AnimKey(t: 0, v: 0, curve: 0), AnimKey(t: 1, v: 1)]),
  ('Ease in', [AnimKey(t: 0, v: 0, curve: 1), AnimKey(t: 1, v: 1)]),
  ('Ease out', [AnimKey(t: 0, v: 0, curve: 2), AnimKey(t: 1, v: 1)]),
  ('Ease in-out', [AnimKey(t: 0, v: 0, curve: 3), AnimKey(t: 1, v: 1)]),
  ('Cubic in', [AnimKey(t: 0, v: 0, curve: 4), AnimKey(t: 1, v: 1)]),
  ('Cubic out', [AnimKey(t: 0, v: 0, curve: 5), AnimKey(t: 1, v: 1)]),
  ('Inverted', [AnimKey(t: 0, v: 1, curve: 0), AnimKey(t: 1, v: 0)]),
];

// ---- a stage

class FilterStage {
  FilterStage(this.kind) : a = 0, b = 0, c = 0, d = 0 {
    final s = filterSettings(kind);
    for (var i = 0; i < s.length; i++) {
      setting(i, s[i].def);
    }
    if (kind == FilterKind.curve) curve = straightCurve();
  }

  FilterKind kind;
  String name = '';
  bool enabled = true;
  double a, b, c, d;
  MathOp op = MathOp.multiply;
  List<AnimKey> curve = [];

  double getSetting(int i) => switch (i) {
    0 => a,
    1 => b,
    2 => c,
    _ => d,
  };

  void setSetting(int i, double v) => setting(i, v);

  void setting(int i, double v) {
    switch (i) {
      case 0:
        a = v;
      case 1:
        b = v;
      case 2:
        c = v;
      default:
        d = v;
    }
  }

  Json toJson() {
    final o = <String, dynamic>{'type': kind.key};
    if (name.isNotEmpty) o['name'] = name;
    if (!enabled) o['enabled'] = false;
    final s = filterSettings(kind);
    for (var i = 0; i < s.length; i++) {
      o[String.fromCharCode(97 + i)] = getSetting(i);
    }
    if (kind == FilterKind.math) o['op'] = op.key;
    if (kind == FilterKind.curve) {
      o['curve'] = [for (final k in curve) k.toJson()];
    }
    return o;
  }

  /// A stage as a file holds it; null for a kind this version does not know. Settings are kept within their range.
  static FilterStage? fromJson(Json o) {
    final kind = FilterKind.fromKey(strOf(o['type']));
    if (kind == null) return null;
    final s = FilterStage(kind)
      ..name = strOf(o['name']).trim()
      ..enabled = boolOf(o['enabled'], true);
    final defs = filterSettings(kind);
    for (var i = 0; i < defs.length; i++) {
      s.setting(
        i,
        clampD(
          numOf(o[String.fromCharCode(97 + i)], defs[i].def),
          defs[i].min,
          defs[i].max,
        ),
      );
    }
    if (kind == FilterKind.math) s.op = MathOp.fromKey(strOf(o['op']));
    if (kind == FilterKind.curve) {
      s.curve = [for (final k in listOf(o['curve'])) AnimKey.fromJson(mapOf(k))]
        ..sort((x, y) => x.t.compareTo(y.t));
      if (s.curve.isEmpty) s.curve = straightCurve();
    }
    return s;
  }
}

/// Every stage valid, its settings within their range, at most [kFiltersMax] of them.
List<Json> cleanFilters(List<Json> filters) {
  final out = <Json>[];
  for (final f in filters) {
    final s = FilterStage.fromJson(f);
    if (s != null && out.length < kFiltersMax) out.add(s.toJson());
  }
  return out;
}

bool movesOverTime(List<FilterStage> stages) => stages.any(
  (f) =>
      f.enabled &&
      f.kind != FilterKind.curve &&
      f.kind != FilterKind.math &&
      f.kind != FilterKind.clamp &&
      f.kind != FilterKind.steps &&
      f.kind != FilterKind.threshold,
);

// ---- the processor

/// A chain of filters on one value (0..1): input() when the operator sets it, step() as time goes by. pxs-core runs it.
class FilterProcessor {
  final PxsFilterChain _chain = PxsFilterChain();
  List<double> stageOut = [];

  double? get level => _chain.level;

  void input(double raw) => _chain.input(raw);

  List<PxsFilterStage> _stages = const [];

  void configure(List<FilterStage> filters) {
    _stages = [
      for (final f in filters)
        PxsFilterStage(
          f.kind.core,
          enabled: f.enabled,
          a: f.a,
          b: f.b,
          c: f.c,
          d: f.d,
          op: f.op.core,
          curve: [for (final k in f.curve) _coreKey(k)],
        ),
    ];
  }

  double? step(double dt) {
    final y = _chain.step(_stages, dt);
    stageOut = _chain.stageOutputs;
    return y;
  }

  /// Its native chain is freed now (otherwise when it is collected).
  void dispose() => _chain.dispose();
}

// Editors can mutate a stage or a curve key in place. Compare against a
// detached snapshot so only edits need JSON conversion and stage preparation.
bool _sameSettings(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameSettings(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_sameSettings(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

class _Run {
  final processor = FilterProcessor();
  Object? settings;
  bool timed = false;
  double last = 0, quiet = 0, patience = 2;
  bool live = false;
}

/// Runs the filters of every tile that has some: what is set goes through them before it is sent; the ones that
/// move by themselves go on at each frame.
class FilterRunner {
  final Map<int, _Run> _runs = {};

  /// The operator set a value (0..1 of the tile's range). The value to send now (null: a stage holds it back for now).
  double? input(int id, List<Json> filters, double x) {
    if (!x.isFinite) return null;
    final r = _runs.putIfAbsent(id, _Run.new);
    if (!_sameSettings(filters, r.settings)) {
      final stages = [for (final f in filters) ?FilterStage.fromJson(f)];
      r.processor.configure(stages);
      r.settings = jsonDecode(jsonEncode(filters));
      r.timed = movesOverTime(stages);
      var patience = 2.0;
      for (final s in stages) {
        if (s.enabled) patience = math.max(patience, 2 + s.a + s.b);
      }
      r.patience = math.min(patience, 70);
    }
    r.processor.input(clampD(x, 0, 1));
    final out = r.processor.step(0);
    r.live = r.timed;
    r.quiet = 0;
    if (out == null) return null;
    r.last = clampD(out, 0, 1);
    return r.last;
  }

  /// [dt] seconds go by: the tiles whose result moved, with it (0..1).
  List<(int, double)> step(double dt) {
    final moved = <(int, double)>[];
    for (final e in _runs.entries) {
      final r = e.value;
      if (!r.live) continue;
      final out = r.processor.step(dt);
      final v = out != null ? clampD(out, 0, 1) : r.last;
      if (out != null && (v - r.last).abs() > 1e-6) {
        r.last = v;
        r.quiet = 0;
        moved.add((e.key, v));
      } else if ((r.quiet += dt) > r.patience) {
        r.live = false;
      }
    }
    return moved;
  }

  /// What the stages made of the last value of a tile: (what came in, the value after each stage).
  (double, List<double>)? trace(int id) {
    final r = _runs[id];
    final l = r?.processor.level;
    if (r == null || l == null) return null;
    return (l, r.processor.stageOut);
  }

  bool get active => _runs.values.any((r) => r.live);

  void forget(int id) => _runs.remove(id)?.processor.dispose();

  void clear() {
    for (final r in _runs.values) {
      r.processor.dispose();
    }
    _runs.clear();
  }
}
