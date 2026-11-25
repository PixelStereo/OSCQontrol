// The filters of a tile (the interaction filters of Pixel Stereo, as the desktop application has them): what a slider or
// a switch sends goes through its stages in their order, each on or off. The chain works on the tile's range as 0..1.
// A stage that moves by itself (Average, Damper, Delay, Hold...) goes on after the operator let go: step() is called every frame.
import 'dart:convert';
import 'dart:math' as math;

import 'json.dart';

enum FilterKind {
  average(
    'average',
    'Average',
    'Smoothing',
    'The mean of what was set over a window of time: a steadier value.',
  ),
  weightedAverage(
    'weighted_average',
    'Weighted Average',
    'Smoothing',
    'Follows what is set with a soft lag: the smoothing is the time to get there.',
  ),
  pulseDetection(
    'pulse_detection',
    'Pulse Detection',
    'Trigger',
    'A sudden rise gives a pulse that fades.',
  ),
  attackRelease(
    'attack_release',
    'Attack Release',
    'Smoothing',
    'Rises in the attack time and falls in the release time.',
  ),
  damper(
    'damper',
    'Damper',
    'Smoothing',
    'A spring: follows with a little life; damping 1 does not overshoot.',
  ),
  curve(
    'curve',
    'Curve',
    'Shape',
    'Reshapes the value with a curve (the presets are the usual ones).',
  ),
  math(
    'math',
    'Math',
    'Shape',
    'An operation on the value: add, multiply, power, round, invert…',
  ),
  clamp(
    'clamp',
    'Clamp',
    'Shape',
    "Keeps the value between two limits (0 to 1 of the tile's range).",
  ),
  steps('steps', 'Steps', 'Shape', 'Rounds the value to a number of steps.'),
  threshold(
    'threshold',
    'Threshold',
    'Shape',
    'On above the threshold, off below, with a margin so that it does not flicker.',
  ),
  delay('delay', 'Delay', 'Timing', 'What is set arrives later.'),
  speed(
    'speed',
    'Speed',
    'Timing',
    'The speed of the value (how fast it moves) instead of the value.',
  ),
  remap(
    'remap',
    'Remap',
    'Shape',
    'Takes a part of the range (In) and spreads it over another (Out).',
  ),
  toggle(
    'toggle',
    'Toggle',
    'Trigger',
    'Each time the value goes over the threshold, it flips between on and off.',
  ),
  envelope(
    'envelope',
    'Envelope',
    'Trigger',
    'A trigger gives an ADSR: attack, decay, sustain, release.',
  ),
  hold(
    'hold',
    'Hold',
    'Timing',
    'A fall is held for a time before it follows.',
  ),
  debounce(
    'debounce',
    'Debounce',
    'Timing',
    'Follows once the value has stopped changing for a time: a flicker is ignored.',
  ),
  autoReturn(
    'return',
    'Auto Return',
    'Timing',
    'Leaves its rest value for a time, then goes back to it.',
  );

  const FilterKind(this.key, this.title, this.group, this.about);
  final String key;
  final String title, group, about;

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
List<FilterSetting> filterSettings(FilterKind k) => switch (k) {
  FilterKind.average => [const FilterSetting('Window', ' s', 0.01, 5, 0.2)],
  FilterKind.weightedAverage => [
    const FilterSetting('Smoothing', ' s', 0.01, 5, 0.2),
  ],
  FilterKind.pulseDetection => [
    const FilterSetting('Threshold', '', 0.01, 1, 0.2),
    const FilterSetting('Decay', ' s', 0.01, 5, 0.3),
  ],
  FilterKind.attackRelease => [
    const FilterSetting('Attack', ' s', 0.001, 5, 0.05),
    const FilterSetting('Release', ' s', 0.001, 5, 0.5),
  ],
  FilterKind.damper => [
    const FilterSetting('Response', ' s', 0.02, 5, 0.4),
    const FilterSetting('Damping', '', 0.05, 2, 0.4),
  ],
  FilterKind.curve => const [],
  FilterKind.math => [const FilterSetting('Value', '', -100, 100, 1)],
  FilterKind.clamp => [
    const FilterSetting('Min', '', 0, 1, 0),
    const FilterSetting('Max', '', 0, 1, 1),
  ],
  FilterKind.steps => [const FilterSetting('Steps', '', 2, 64, 4)],
  FilterKind.threshold => [
    const FilterSetting('Threshold', '', 0, 1, 0.5),
    const FilterSetting('Margin', '', 0, 0.5, 0.05),
  ],
  FilterKind.delay => [const FilterSetting('Delay', ' s', 0, 10, 0.5)],
  FilterKind.speed => [
    const FilterSetting('Full scale', ' /s', 0.01, 100, 1),
    const FilterSetting('Smoothing', ' s', 0.001, 5, 0.1),
  ],
  FilterKind.toggle => [const FilterSetting('Threshold', '', 0, 1, 0.5)],
  FilterKind.hold => [const FilterSetting('Hold', ' s', 0, 10, 0.5)],
  FilterKind.debounce => [const FilterSetting('Settle', ' s', 0, 10, 0.1)],
  FilterKind.autoReturn => [
    const FilterSetting('After', ' s', 0.01, 60, 1),
    const FilterSetting('Back to', '', -1000, 1000, 0),
  ],
  FilterKind.envelope => [
    const FilterSetting('Attack', ' s', 0.001, 5, 0.005),
    const FilterSetting('Decay', ' s', 0.001, 10, 0.3),
    const FilterSetting('Sustain', '', 0, 1, 0),
    const FilterSetting('Release', ' s', 0.001, 10, 0.3),
  ],
  FilterKind.remap => [
    const FilterSetting('In Min', '', 0, 1, 0),
    const FilterSetting('In Max', '', 0, 1, 1),
    const FilterSetting('Out Min', '', 0, 1, 0),
    const FilterSetting('Out Max', '', 0, 1, 1),
  ],
};

enum MathOp {
  add('add', 'x + a'),
  subtract('subtract', 'x − a'),
  multiply('multiply', 'x × a'),
  divide('divide', 'x ÷ a'),
  modulo('modulo', 'x modulo a'),
  power('power', 'x to the power a'),
  min('min', 'smaller of x and a'),
  max('max', 'larger of x and a'),
  abs('abs', 'absolute x'),
  floor('floor', 'x down to a step of a'),
  ceil('ceil', 'x up to a step of a'),
  round('round', 'x to the nearest step of a'),
  oneMinus('one_minus', '1 − x');

  const MathOp(this.key, this.title);
  final String key;
  final String title;

  bool get usesValue => switch (this) {
    MathOp.abs || MathOp.oneMinus => false,
    _ => true,
  };

  static MathOp fromKey(String k) =>
      values.firstWhere((o) => o.key == k, orElse: () => MathOp.multiply);
}

double applyMathOp(MathOp op, double x, double a) {
  switch (op) {
    case MathOp.add:
      return x + a;
    case MathOp.subtract:
      return x - a;
    case MathOp.multiply:
      return x * a;
    case MathOp.divide:
      return a.abs() < 1e-12 ? x : x / a;
    case MathOp.modulo:
      return a.abs() < 1e-12 ? x : x - a * (x / a).floorToDouble();
    case MathOp.power:
      final p = math.pow(x.abs(), a).toDouble();
      return p.isFinite ? (x < 0 ? -p : p) : x;
    case MathOp.min:
      return math.min(x, a);
    case MathOp.max:
      return math.max(x, a);
    case MathOp.abs:
      return x.abs();
    case MathOp.floor:
      return a.abs() < 1e-12 ? x : (x / a).floorToDouble() * a;
    case MathOp.ceil:
      return a.abs() < 1e-12 ? x : (x / a).ceilToDouble() * a;
    case MathOp.round:
      return a.abs() < 1e-12 ? x : (x / a).roundToDouble() * a;
    case MathOp.oneMinus:
      return 1 - x;
  }
}

// ---- the curves of the Curve filter

const kAnimBezier = 6, kAnimHold = 100;

double easeCurve(double t, int curve) {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  switch (curve.clamp(0, 5)) {
    case 0:
      return t;
    case 1:
      return t * t;
    case 2:
      return t * (2 - t);
    case 3:
      return t * t * (3 - 2 * t);
    case 4:
      return t * t * t;
    default:
      return 1 - (1 - t) * (1 - t) * (1 - t);
  }
}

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

double _cubic(double a, double b, double c, double d, double s) {
  final u = 1 - s;
  return u * u * u * a + 3 * u * u * s * b + 3 * u * s * s * c + s * s * s * d;
}

/// The value of a keyed curve at [position] (0..1); null: no keys.
double? curveValueAt(List<AnimKey> keys, double position) {
  if (keys.isEmpty) return null;
  if (position <= keys.first.t) return keys.first.v;
  if (position >= keys.last.t) return keys.last.v;
  for (var k = 0; k + 1 < keys.length; k++) {
    final a = keys[k], b = keys[k + 1];
    if (position >= b.t) continue;
    if (a.curve == kAnimHold || b.t - a.t <= 1e-9) return a.v;
    if (a.curve == kAnimBezier) {
      final span = math.max(0.0, b.t - a.t);
      final t1 = a.t + (a.hasOut ? clampD(a.outDt, 0, span) : span / 3);
      final v1 = a.v + (a.hasOut ? a.outDv : 0);
      final t2 = b.t + (b.hasIn ? clampD(b.inDt, -span, 0) : -span / 3);
      final v2 = b.v + (b.hasIn ? b.inDv : 0);
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 40; i++) {
        final mid = (lo + hi) / 2;
        if (_cubic(a.t, t1, t2, b.t, mid) < position) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return _cubic(a.v, v1, v2, b.v, (lo + hi) / 2);
    }
    return a.v +
        (b.v - a.v) * easeCurve((position - a.t) / (b.t - a.t), a.curve);
  }
  return keys.last.v;
}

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

class _StageState {
  _StageState(this.kind);
  final FilterKind kind;
  double y = 0, slow = 0, prev = 0, v = 0, peak = 1;
  bool high = false, started = false;
  int phase = 0;
  final List<(double, double)> window = [];
}

/// A chain of filters on one value (0..1): input() when the operator sets it, step() as time goes by.
class FilterProcessor {
  double? _level;
  bool _fresh = false;
  double _time = 0;
  List<_StageState> _stages = [];
  List<double> stageOut = [];

  double? get level => _level;

  void input(double raw) {
    if (!raw.isFinite) return;
    _level = raw;
    _fresh = true;
  }

  double _toward(double dt, double from, double to, double tau) =>
      from + (to - from) * (1.0 - math.exp(-dt / tau));

  double? step(List<FilterStage> filters, double dt) {
    final level = _level;
    if (level == null) return null;
    dt = clampD(dt, 0, 0.25);
    _time += dt;
    var y = level;
    if (_stages.length != filters.length) {
      _stages = [for (final f in filters) _StageState(f.kind)];
    }
    stageOut = List.filled(filters.length, 0);
    for (var i = 0; i < filters.length; i++) {
      final f = filters[i];
      if (_stages[i].kind != f.kind) _stages[i] = _StageState(f.kind);
      final st = _stages[i];
      if (!f.enabled) {
        stageOut[i] = y;
        continue;
      }
      final x = y;
      if (!st.started) {
        st.y =
            f.kind == FilterKind.pulseDetection ||
                f.kind == FilterKind.speed ||
                f.kind == FilterKind.envelope
            ? 0.0
            : x;
        st.slow = st.prev = x;
        st.v = 0;
        st.high =
            f.kind != FilterKind.toggle &&
            f.kind != FilterKind.envelope &&
            f.kind != FilterKind.autoReturn &&
            x >= f.a;
        st.started = true;
      }
      final a = math.max(1e-3, f.a), b = math.max(1e-3, f.b);
      switch (f.kind) {
        case FilterKind.average:
          st.window.add((_time, x));
          while (st.window.isNotEmpty && st.window.first.$1 < _time - a) {
            st.window.removeAt(0);
          }
          var sum = 0.0;
          for (final w in st.window) {
            sum += w.$2;
          }
          y = st.window.isEmpty ? x : sum / st.window.length;
        case FilterKind.weightedAverage:
          y = st.y = _toward(dt, st.y, x, a / 3.0);
        case FilterKind.pulseDetection:
          if (_fresh && x - st.slow > a) {
            st.y = 1.0;
          } else {
            st.y = math.max(0.0, st.y - dt / b);
          }
          st.slow = _toward(dt, st.slow, x, 0.25);
          y = st.y;
        case FilterKind.attackRelease:
          y = st.y = _toward(dt, st.y, x, (x > st.y ? a : b) / 3.0);
        case FilterKind.damper:
          final w = 2.0 * math.pi / a;
          final n = math.max(1, (dt / 0.002).ceil());
          final h = dt / n;
          for (var k = 0; k < n; k++) {
            st.v += (w * w * (x - st.y) - 2.0 * b * w * st.v) * h;
            st.y += st.v * h;
          }
          y = st.y;
        case FilterKind.curve:
          final c = curveValueAt(f.curve, clampD(x, 0, 1));
          if (c != null && c.isFinite) y = c;
        case FilterKind.math:
          final r = applyMathOp(f.op, x, f.a);
          if (r.isFinite) y = r;
        case FilterKind.clamp:
          y = clampD(x, math.min(f.a, f.b), math.max(f.a, f.b));
        case FilterKind.steps:
          final n = clampI(f.a.round(), 2, 1024);
          y = (clampD(x, 0, 1) * (n - 1)).roundToDouble() / (n - 1);
        case FilterKind.threshold:
          final half = math.max(0.0, f.b) / 2;
          if (x >= f.a + half) {
            st.high = true;
          } else if (x < f.a - half) {
            st.high = false;
          }
          y = st.high ? 1.0 : 0.0;
        case FilterKind.delay:
          st.window.add((_time, x));
          final then = _time - math.max(0.0, f.a);
          while (st.window.length > 1 && st.window[1].$1 <= then) {
            st.window.removeAt(0);
          }
          y = st.window.first.$2;
        case FilterKind.remap:
          final span = f.b - f.a;
          final n = span.abs() < 1e-12
              ? (x >= f.b ? 1.0 : 0.0)
              : clampD((x - f.a) / span, 0, 1);
          y = f.c + n * (f.d - f.c);
        case FilterKind.envelope:
          final attack = math.max(1e-3, f.a),
              decay = math.max(1e-3, f.b),
              release = math.max(1e-3, f.d);
          final sustain = clampD(f.c, 0, 1);
          final gate = x > 1e-3;
          if (gate && !st.high) {
            st.phase = 1;
            st.peak = clampD(x, 0, 1);
          } else if (!gate && st.high && st.phase != 0) {
            st.phase = 4;
          }
          st.high = gate;
          void fall(double to, double time) {
            st.y += (to - st.y) * (1.0 - math.exp(-dt * 4.6 / time));
            if ((st.y - to).abs() < 1e-3) st.y = to;
          }
          switch (st.phase) {
            case 1:
              st.y += dt / attack;
              if (st.y >= 1.0) {
                st.y = 1.0;
                st.phase = 2;
              }
            case 2:
              fall(sustain, decay);
              if (st.y == sustain) st.phase = sustain > 0 ? 3 : 0;
            case 3:
              st.y = sustain;
            case 4:
              fall(0.0, release);
              if (st.y == 0.0) st.phase = 0;
            default:
              break;
          }
          y = st.y * st.peak;
        case FilterKind.hold:
          if (x >= st.y) {
            st.y = x;
            st.v = 0;
          } else {
            st.v += dt;
            if (st.v >= f.a) {
              st.y = x;
              st.v = 0;
            }
          }
          y = st.y;
        case FilterKind.debounce:
          if ((x - st.prev).abs() > 1e-9) {
            st.prev = x;
            st.v = 0;
          } else {
            st.v += dt;
          }
          if (st.v >= f.a) st.y = x;
          y = st.y;
        case FilterKind.autoReturn:
          if ((x - f.b).abs() <= 1e-9) {
            st.high = false;
            st.v = 0;
            y = x;
          } else {
            if (!st.high) st.v += dt;
            if (st.v >= f.a) st.high = true;
            y = st.high ? f.b : x;
          }
        case FilterKind.toggle:
          final above = x > f.a;
          if (above && !st.high) st.v = st.v > 0.5 ? 0.0 : 1.0;
          st.high = above;
          y = st.v;
        case FilterKind.speed:
          final rate = dt > 0 ? (x - st.prev).abs() / dt : 0.0;
          st.prev = x;
          st.y = _toward(dt, st.y, clampD(rate / a, 0, 1), b);
          y = st.y;
      }
      if (!y.isFinite) y = x;
      stageOut[i] = y;
    }
    _fresh = false;
    return y;
  }
}

class _Run {
  final processor = FilterProcessor();
  String signature = '';
  List<FilterStage> stages = [];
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
    final sig = jsonEncode(filters);
    if (sig != r.signature) {
      r.signature = sig;
      r.stages = [for (final f in filters) ?FilterStage.fromJson(f)];
      var patience = 2.0;
      for (final s in r.stages) {
        if (s.enabled) patience = math.max(patience, 2 + s.a + s.b);
      }
      r.patience = math.min(patience, 70);
    }
    r.processor.input(clampD(x, 0, 1));
    final out = r.processor.step(r.stages, 0);
    r.live = movesOverTime(r.stages);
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
      final out = r.processor.step(r.stages, dt);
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

  void forget(int id) => _runs.remove(id);

  void clear() => _runs.clear();
}
