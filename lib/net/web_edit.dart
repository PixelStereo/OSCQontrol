// What a browser may change of a tile (its settings, filters and physics), as pxs-qt's controls server takes it
// (Control::applyProps, filterCatalog, forPhysics): kept within bounds, anything else ignored.
import 'dart:math' as math;

import '../core/control.dart';
import '../core/filters.dart';
import '../core/json.dart';

/// What the filter editor of a tile offers.
Map<String, Object?> filterCatalog() => {
  'filters': [
    for (final k in FilterKind.values)
      {
        'key': k.key,
        'name': k.title,
        'group': k.group,
        'about': k.about,
        'settings': [
          for (final (i, s) in filterSettings(k).indexed)
            {
              'id': String.fromCharCode(97 + i),
              'name': s.name,
              'suffix': s.suffix.trim(),
              'min': s.min,
              'max': s.max,
              'def': s.def,
            },
        ],
      },
  ],
  'ops': [
    for (final o in MathOp.values)
      {'key': o.key, 'name': o.title, 'value': o.usesValue},
  ],
  'curves': [
    for (final (name, keys) in curvePresets())
      {
        'name': name,
        'curve': [for (final k in keys) k.toJson()],
      },
  ],
  'max': kFiltersMax,
};

double? _finite(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

String _left(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// The settings of a tile, as its sheet on the page sends them.
void applyProps(Control c, Json p) {
  if (p['name'] is String) c.name = _left(p['name'] as String, 60);
  if (p.containsKey('widget')) {
    c.widget = Control.cleanWidget(strOf(p['widget']));
  }
  if (p.containsKey('accent')) {
    c.accent = Control.cleanAccent(strOf(p['accent']));
  }
  final filtered = c.kind == ControlKind.slider || c.kind == ControlKind.toggle;
  if (p['filters'] is List && filtered) {
    c.filters = [
      for (final f in listOf(p['filters']))
        if (f is Map) mapOf(f),
    ];
  }
  if (c.physical && p['physics'] is Map) c.physics.apply(mapOf(p['physics']));

  // targets, by their position: range, curve, axis; one that is left out is removed
  if (c.targets.isNotEmpty && p['targets'] is List) {
    final next = <Target>[];
    final kept = <int>[]; // the positions they had
    for (final v in listOf(p['targets']).take(Control.targetsMax)) {
      final t = mapOf(v);
      final i = t['i'] is int ? t['i'] as int : -1;
      if (i < 0 || i >= c.targets.length || kept.contains(i)) continue;
      final n = c.targets[i].clone();
      n.outMin = clampD(_finite(t['min']) ?? n.outMin, -1e9, 1e9);
      n.outMax = clampD(_finite(t['max']) ?? n.outMax, -1e9, 1e9);
      n.curve = clampD(_finite(t['curve']) ?? n.curve, 0.1, 10);
      if (t['axis'] is num) n.axis = (t['axis'] as num).toInt() == 1 ? 1 : 0;
      next.add(n);
      kept.add(i);
    }
    final was = _finite(p['feedback'])?.toInt() ?? c.feedback;
    c.targets = next;
    c.feedback = kept.indexOf(was); // the same target, wherever it is now
  } else if (p['feedback'] is num && c.targets.isNotEmpty) {
    final f = _finite(p['feedback'])?.toInt() ?? -1;
    c.feedback = f >= 0 && f < c.targets.length ? f : -1;
  }

  if (c.kind == ControlKind.adsr) {
    c.max = clampD(_finite(p['max']) ?? c.max, 0.1, 60);
  }
  if (c.kind == ControlKind.multi) {
    c.count = clampI(
      _finite(p['count'])?.toInt() ?? c.count,
      2,
      Control.multiMax,
    );
    while (c.multi.length < c.count) {
      c.multi.add(c.def);
    }
    if (c.multi.length > c.count) c.multi.length = c.count;
  }
  if (c.kind == ControlKind.points) _points(c, p);
  if (c.kind == ControlKind.slider || c.kind == ControlKind.multi) {
    if (c.kind == ControlKind.slider &&
        c.boundParam.isNotEmpty &&
        (p.containsKey('min') ||
            p.containsKey('max') ||
            p.containsKey('step'))) {
      c.ownRange = true; // its range is its own from now on
    }
    if (p['ownRange'] is bool) c.ownRange = p['ownRange'] as bool;
    c.min = _finite(p['min']) ?? c.min;
    c.max = _finite(p['max']) ?? c.max;
    c.step = _finite(p['step']) ?? c.step;
    c.def = _finite(p['default']) ?? c.def;
    if (p['unit'] is String) c.unit = _left(p['unit'] as String, 8);
    c.curve = clampD(_finite(p['curve']) ?? c.curve, 0.1, 10);
    c.step = clampD(c.step, 1e-6, math.max(1e-6, (c.max - c.min).abs()));
  }
}

/// The balls, as the page has them (a new one is a copy of the last), their number and their range.
void _points(Control c, Json p) {
  if (p['balls'] is List) {
    final next = <Ball>[];
    for (final (i, v) in listOf(p['balls']).take(Control.pointsMax).indexed) {
      final Ball b;
      if (i < c.balls.length) {
        b = c.balls[i].clone();
      } else {
        b = c.balls.isEmpty
            ? Ball(minX: c.min, maxX: c.max, minY: c.min, maxY: c.max)
            : (c.balls.last.clone()
                ..px = ''
                ..py = ''
                ..name = '');
      }
      b.apply(mapOf(v));
      next.add(b);
    }
    if (next.isNotEmpty) {
      c.balls = next;
      c.count = next.length;
    }
  }
  c.count = clampI(
    _finite(p['count'])?.toInt() ?? c.count,
    1,
    Control.pointsMax,
  );
  c.min = _finite(p['min']) ?? c.min;
  c.max = _finite(p['max']) ?? c.max;
  if (!(c.max > c.min)) c.max = c.min + 1;
  while (c.points.length < c.count) {
    c.points.add([(c.min + c.max) / 2, (c.min + c.max) / 2]);
  }
  if (c.points.length > c.count) c.points.length = c.count;
}
