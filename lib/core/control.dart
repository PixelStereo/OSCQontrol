// A control: a value the operator makes (a slider, a switch, a selector, a button, a color, an envelope, a row of
// sliders, a pad with several points) or a view of a parameter of a device, shown on a page. The model and its JSON
// are the same as the desktop application's (pxs::controls::Control).
import 'dart:math' as math;

import 'package:pxs_flutter/pxs_flutter.dart' show PxsPhysics;

import 'json.dart';

enum ControlKind {
  slider,
  toggle,
  choice,
  button,
  color,
  pad,
  group,
  adsr,
  multi,
  points,
  text,
}

extension ControlKindInfo on ControlKind {
  String get key => name;

  String get title => switch (this) {
    ControlKind.slider => 'Slider',
    ControlKind.toggle => 'Toggle',
    ControlKind.choice => 'Selector',
    ControlKind.button => 'Button',
    ControlKind.color => 'Color',
    ControlKind.pad => '2D slider',
    ControlKind.group => 'Section',
    ControlKind.adsr => 'ADSR',
    ControlKind.multi => 'Multi-slider',
    ControlKind.points => 'Multi-point pad',
    ControlKind.text => 'Text',
  };

  static ControlKind fromKey(String s) {
    for (final k in ControlKind.values) {
      if (k.name == s) return k;
    }
    return ControlKind.slider;
  }
}

/// How a number moves (Lemur's physics): Interpolate glides to the hand; Mass-Spring is attracted to the finger and,
/// let go, goes on with the push it got.
class Physics {
  Physics({
    this.mode = 0,
    this.friction = 5,
    this.attraction = 120,
    this.tension = 0,
    this.wall = 0.6,
    this.rate = 12,
  });

  static const none = 0, interpolate = 1, massSpring = 2;
  int mode;
  double friction, attraction, tension, wall, rate;

  bool get on => mode != none;

  Physics clone() => Physics(
    mode: mode,
    friction: friction,
    attraction: attraction,
    tension: tension,
    wall: wall,
    rate: rate,
  );

  Json toJson() => {
    'mode': mode,
    'friction': friction,
    'attraction': attraction,
    'tension': tension,
    'wall': wall,
    'rate': rate,
  };

  void apply(Json p) {
    double n(String k, double lo, double hi, double into) =>
        p[k] is num && (p[k] as num).isFinite
        ? clampD((p[k] as num).toDouble(), lo, hi)
        : into;
    if (p['mode'] is num) mode = clampI(intOf(p['mode'], mode), 0, 2);
    // pxs-core's ranges
    friction = n('friction', 0, PxsPhysics.frictionMax, friction);
    attraction = n('attraction', 0, PxsPhysics.attractionMax, attraction);
    tension = n('tension', 0, PxsPhysics.tensionMax, tension);
    wall = n('wall', 0, PxsPhysics.wallMax, wall);
    rate = n('rate', PxsPhysics.rateMin, PxsPhysics.rateMax, rate);
  }

  @override
  bool operator ==(Object other) =>
      other is Physics &&
      mode == other.mode &&
      friction == other.friction &&
      attraction == other.attraction &&
      tension == other.tension &&
      wall == other.wall &&
      rate == other.rate;

  @override
  int get hashCode =>
      Object.hash(mode, friction, attraction, tension, wall, rate);
}

/// One parameter a macro sends to: the control's value (0..1 of its own range) goes through a curve to this
/// parameter's own range, [outMin] where the control is lowest and [outMax] where it is highest (outMin above outMax: inverted).
class Target {
  Target({
    required this.scope,
    required this.path,
    this.outMin = 0,
    this.outMax = 1,
    this.curve = 1,
    this.axis = 0,
    this.label = '',
  });

  int scope;
  String path;
  double outMin, outMax, curve;
  int axis; // a pad sends its X to the targets of axis 0 and its Y to those of axis 1
  String label; // derived, not kept

  Target clone() => Target(
    scope: scope,
    path: path,
    outMin: outMin,
    outMax: outMax,
    curve: curve,
    axis: axis,
    label: label,
  );

  Json toJson() => {
    'scope': '$scope',
    'path': path,
    'min': outMin,
    'max': outMax,
    'curve': curve,
    'axis': axis,
  };
}

/// A ball of a Points control: where its X and Y go (OSC addresses on the control's device), the range of each, its name, color and physics.
class Ball {
  Ball({
    this.name = '',
    this.px = '',
    this.py = '',
    this.accent = '',
    this.minX = 0,
    this.maxX = 1,
    this.minY = 0,
    this.maxY = 1,
    Physics? physics,
    this.own = false,
  }) : physics = physics ?? Physics();

  String name, px, py, accent;
  double minX, maxX, minY, maxY;
  Physics physics;
  bool own; // a physics of its own, over the control's

  Ball clone() => Ball(
    name: name,
    px: px,
    py: py,
    accent: accent,
    minX: minX,
    maxX: maxX,
    minY: minY,
    maxY: maxY,
    physics: physics.clone(),
    own: own,
  );

  static String cleanAddress(String a) =>
      a.isEmpty || (a.startsWith('/') && a.length < 200) ? a : '';

  Json toJson() => {
    'name': name,
    'x': px,
    'y': py,
    'accent': accent,
    'minX': minX,
    'maxX': maxX,
    'minY': minY,
    'maxY': maxY,
    'own': own,
    'physics': physics.toJson(),
  };

  void apply(Json o) {
    if (o['name'] is String) {
      final s = o['name'] as String;
      name = s.length > 30 ? s.substring(0, 30) : s;
    }
    if (o['x'] is String) px = cleanAddress(o['x'] as String);
    if (o['y'] is String) py = cleanAddress(o['y'] as String);
    if (o.containsKey('accent')) {
      final a = strOf(o['accent']);
      accent = a.length == 7 && a.startsWith('#') ? a.toLowerCase() : '';
    }
    minX = numOf(o['minX'], minX);
    maxX = numOf(o['maxX'], maxX);
    minY = numOf(o['minY'], minY);
    maxY = numOf(o['maxY'], maxY);
    if (!(maxX > minX)) maxX = minX + 1;
    if (!(maxY > minY)) maxY = minY + 1;
    if (o['own'] is bool) own = o['own'] as bool;
    if (o['physics'] is Map) physics.apply(mapOf(o['physics']));
  }
}

class Control {
  Control({this.kind = ControlKind.slider, this.name = 'Control'});

  static const gridColumns = 12,
      gridRowsMax = 400,
      targetsMax = 32,
      multiMax = 32,
      pointsMax = 16,
      textMax = 1024;
  static const adsrKeys = ['attack', 'decay', 'sustain', 'release'];

  int id = 0;
  String name;
  String key = ''; // its address, `control/<key>`: derived from the name, unique among the controls
  ControlKind kind;
  int group = 0; // the Group that holds it (0: the page)
  int span = 1;
  // Its place on the page's grid of 12 columns (x, y, w, h in cells). gw = 0: not placed yet, the page flows it where it fits
  int gx = 0, gy = 0, gw = 0, gh = 0;
  String widget = '', accent = '';
  bool showName = true, showHierarchy = true;
  double curve = 1;
  Physics physics = Physics();
  List<Target> targets =
      []; // a macro: sends its own value to several parameters
  int feedback = -1; // a macro: which target gives the value the tile shows
  int boundScope =
      0; // a view of a parameter: the device's id, and the address there
  String boundParam = '', boundParam2 = '', boundLabel = '';
  int physTarget =
      0; // a slider that is a view of a physics setting of another control
  String physKey = '';
  bool signal =
      false; // what it shows is a signal the device emits: shown, never set
  bool readOnly = false;
  bool ownRange =
      false; // the tile's range is its own, the parameter's is only a limit
  int columns = 2; // Group
  double min = 0, max = 1, step = 0.01;
  String unit = '';
  double def = 0;
  List<String> choices = [];
  double value = 0, value2 = 0;
  List<double> rgb = [1, 1, 1];
  List<double> adsr = [0.05, 0.2, 0.7, 0.4];
  int count = 8;
  List<double> multi = [];
  List<List<double>> points = [];
  List<Ball> balls = [];
  List<Json> filters = [];
  String text = ''; // Text: its words

  bool get isGroup => kind == ControlKind.group;
  bool get macro => targets.isNotEmpty;
  bool get bound =>
      boundParam.isNotEmpty || (kind == ControlKind.points && boundScope != 0);
  bool get hasFilters => filters.any((f) => f['enabled'] != false);

  /// Every address this control reads and sets.
  List<String> get boundPaths => [
    for (final p in [boundParam, boundParam2])
      if (p.isNotEmpty) p,
    for (final b in balls) ...[
      if (b.px.isNotEmpty) b.px,
      if (b.py.isNotEmpty) b.py,
    ],
  ];

  /// The OSC containers shared by the parameters of this widget.
  String get hierarchy {
    final bound = boundPaths;
    final paths = bound.isEmpty ? targets.map((t) => t.path) : bound;
    List<String>? shared;
    for (final path in paths) {
      final parts = path.split('/').where((part) => part.isNotEmpty).toList();
      if (parts.length < 2) return '';
      parts.removeLast();
      if (shared == null) {
        shared = parts;
      } else {
        var i = 0;
        while (i < shared.length && i < parts.length && shared[i] == parts[i]) {
          i++;
        }
        if (i == 0) return '';
        shared.length = i;
      }
    }
    return shared?.join('/') ?? '';
  }

  List<double> pointRange(int i) => i < balls.length
      ? [balls[i].minX, balls[i].maxX, balls[i].minY, balls[i].maxY]
      : [min, max, min, max];

  Physics physicsOf(int point) =>
      point < balls.length && balls[point].own ? balls[point].physics : physics;

  bool get physical =>
      kind == ControlKind.slider ||
      kind == ControlKind.pad ||
      kind == ControlKind.multi ||
      kind == ControlKind.points;

  bool get moving {
    if (kind == ControlKind.points && balls.isNotEmpty) {
      for (var i = 0; i < balls.length; i++) {
        if (physicsOf(i).on) return true;
      }
      return false;
    }
    return physical && physics.on;
  }

  // ---- how the tile is drawn

  static const widgetChoices = <ControlKind, List<String>>{
    ControlKind.slider: [
      'fader',
      'vfader',
      'knob',
      'number',
      'slim',
      'vslim',
      'meter',
      'hmeter',
      'readout',
      'graph',
    ],
    ControlKind.toggle: ['switch', 'led'],
    ControlKind.choice: ['buttons', 'menu', 'readout'],
    ControlKind.button: ['hold', 'tap'],
    ControlKind.color: ['picker'],
    ControlKind.pad: ['pad'],
    ControlKind.adsr: ['adsr'],
    ControlKind.multi: ['multi', 'hmulti'],
    ControlKind.points: ['pad'],
    ControlKind.text: ['field', 'readout'],
  };
  static const widgetDefault = <ControlKind, String>{
    ControlKind.slider: 'slim',
    ControlKind.toggle: 'switch',
    ControlKind.choice: 'buttons',
    ControlKind.button: 'hold',
    ControlKind.color: 'picker',
    ControlKind.pad: 'pad',
    ControlKind.adsr: 'adsr',
    ControlKind.multi: 'multi',
    ControlKind.points: 'pad',
    ControlKind.text: 'field',
  };
  static const widgetNames = <String, String>{
    'fader': 'Fader',
    'vfader': 'Vertical fader',
    'slim': 'Slim fader',
    'vslim': 'Slim vertical fader',
    'knob': 'Encoder',
    'number': 'Number',
    'switch': 'Switch',
    'buttons': 'Buttons',
    'menu': 'Menu',
    'hold': 'Hold button',
    'tap': 'Tap button',
    'picker': 'Color',
    'pad': 'XY pad',
    'adsr': 'ADSR',
    'multi': 'Multi-slider',
    'hmulti': 'Horizontal multi-slider',
    'meter': 'Meter',
    'hmeter': 'Horizontal meter',
    'readout': 'Readout',
    'graph': 'Graph',
    'led': 'LED',
    'field': 'Text field',
  };
  static const viewWidgets = {'meter', 'hmeter', 'readout', 'graph', 'led'};

  /// The widget this tile is drawn with: its own when it is one of its kind's, else the default.
  /// A button that only shows a signal the device emits is a lamp.
  String get widgetName => kind == ControlKind.button && signal
      ? 'led'
      : (widgetChoices[kind] ?? const []).contains(widget)
      ? widget
      : (widgetDefault[kind] ?? 'slim');

  /// A view: it shows the value, it does not set it.
  bool get isViewWidget => viewWidgets.contains(widgetName);

  /// The size a new control of this widget takes (cells), as the desktop application's preferences leave it.
  static (int, int) defaultSize(String widget, ControlKind kind) {
    if (kind == ControlKind.group) return (12, 1);
    switch (widget) {
      case 'vfader':
      case 'vslim':
        return (1, 3);
      case 'knob':
        return (2, 2);
      case 'pad':
        return (3, 3);
      case 'adsr':
        return (4, 2);
      case 'multi':
      case 'hmulti':
        return (4, 3);
      case 'meter':
      case 'hmeter':
      case 'readout':
      case 'graph':
      case 'led':
        return (1, 1);
      case 'field':
        return (3, 2); // words: wide, and a line under the name
      case 'picker':
        return (2, 1);
      default:
        return (2, 1);
    }
  }

  /// The size a new control takes on a narrow screen (a phone): wider and taller, so that a finger can play it.
  static (int, int) phoneSize(String widget, int w, int h) => switch (widget) {
    'slim' => (6, 1),
    'fader' => (12, 2),
    'vfader' => (3, 5),
    'vslim' => (2, 4),
    'knob' => (4, 3),
    'number' => (6, 2),
    'meter' => (2, 4),
    'hmeter' => (6, 1),
    'readout' => (6, 2),
    'graph' => (6, 2),
    'switch' => (6, 2),
    'led' => (2, 2),
    'buttons' => (12, 2),
    'menu' => (6, 1),
    'field' => (6, 2),
    'hold' || 'tap' => (4, 2),
    'picker' => (4, 2),
    'pad' => (8, 6),
    'adsr' => (12, 4),
    'multi' || 'hmulti' => (12, 4),
    _ => (math.min(12, w * 2), h),
  };

  /// The smallest a tile of this widget can be.
  (int, int) get minSize {
    if (isViewWidget) return (1, 1);
    if (kind == ControlKind.pad || kind == ControlKind.points) return (2, 2);
    final w = widgetName;
    if (kind == ControlKind.slider && w == 'knob') return (2, 2);
    if (kind == ControlKind.slider && (w == 'vfader' || w == 'vslim')) {
      return (1, 3);
    }
    if (kind == ControlKind.group) return (2, 1);
    return (2, 1);
  }

  static String cleanWidget(String w) =>
      w.length > 12 || !RegExp(r'^[A-Za-z]*$').hasMatch(w)
      ? ''
      : w.toLowerCase();

  static String cleanAccent(String a) =>
      RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(a) ? a.toLowerCase() : '';

  /// The numbers a parameter can be driven from: (label, path after `control/<key>`).
  List<(String, String)> get numberSources => switch (kind) {
    ControlKind.slider => [(name, '')],
    ControlKind.pad => [('$name X', 'x'), ('$name Y', 'y')],
    ControlKind.adsr => [for (final k in adsrKeys) (k, k)],
    ControlKind.multi => [
      for (var i = 0; i < count; i++) ('Slider ${i + 1}', '${i + 1}'),
    ],
    ControlKind.points => [
      for (var i = 0; i < count; i++) ...[
        ('Point ${i + 1} X', 'p${i + 1}/x'),
        ('Point ${i + 1} Y', 'p${i + 1}/y'),
      ],
    ],
    _ => const [],
  };

  /// A value kept within what the control takes.
  double clamped(double v) {
    if (!v.isFinite) return value;
    switch (kind) {
      case ControlKind.slider:
      case ControlKind.pad:
        return clampD(v, math.min(min, max), math.max(min, max));
      case ControlKind.toggle:
      case ControlKind.button:
        return v >= 0.5 ? 1 : 0;
      case ControlKind.choice:
        return choices.isEmpty
            ? 0
            : clampD(v.roundToDouble(), 0, (choices.length - 1).toDouble());
      default:
        return value;
    }
  }

  /// Its values as numbers, to see what changed.
  List<double> get numbers => switch (kind) {
    ControlKind.color => List.of(rgb),
    ControlKind.pad => [value, value2],
    ControlKind.adsr => List.of(adsr),
    ControlKind.multi => List.of(multi),
    ControlKind.points => [for (final q in points) ...q],
    _ => [value],
  };

  Control clone() {
    final c = Control(kind: kind, name: name)
      ..id = id
      ..key = key
      ..group = group
      ..span = span
      ..gx = gx
      ..gy = gy
      ..gw = gw
      ..gh = gh
      ..widget = widget
      ..accent = accent
      ..showName = showName
      ..showHierarchy = showHierarchy
      ..curve = curve
      ..physics = physics.clone()
      ..targets = [for (final t in targets) t.clone()]
      ..feedback = feedback
      ..boundScope = boundScope
      ..boundParam = boundParam
      ..boundParam2 = boundParam2
      ..boundLabel = boundLabel
      ..physTarget = physTarget
      ..physKey = physKey
      ..signal = signal
      ..readOnly = readOnly
      ..ownRange = ownRange
      ..columns = columns
      ..min = min
      ..max = max
      ..step = step
      ..unit = unit
      ..def = def
      ..choices = List.of(choices)
      ..value = value
      ..value2 = value2
      ..rgb = List.of(rgb)
      ..adsr = List.of(adsr)
      ..count = count
      ..multi = List.of(multi)
      ..points = [for (final p in points) List.of(p)]
      ..balls = [for (final b in balls) b.clone()]
      ..filters = [for (final f in filters) Map<String, dynamic>.from(f)]
      ..text = text;
    return c;
  }

  // ---- JSON (the .oscqontrol document)

  Json toJson() {
    final o = <String, dynamic>{
      'id': '$id',
      'name': name,
      'key': key,
      'kind': kind.key,
    };
    if (group != 0) o['group'] = '$group';
    if (span != 1) o['span'] = span;
    if (boundLabel.isNotEmpty && physTarget != 0) o['boundLabel'] = boundLabel;
    if (signal) o['signal'] = true;
    if (readOnly) o['readonly'] = true;
    if (ownRange) o['ownRange'] = true;
    if (bound) {
      final b = <String, dynamic>{'scope': '$boundScope', 'param': boundParam};
      if (boundParam2.isNotEmpty) b['param2'] = boundParam2;
      if (boundLabel.isNotEmpty) b['label'] = boundLabel;
      o['bind'] = b;
    }
    if (physTarget != 0) o['physicsOf'] = {'id': '$physTarget', 'key': physKey};
    if (targets.isNotEmpty) {
      o['targets'] = [for (final t in targets) t.toJson()];
      if (feedback >= 0) o['feedback'] = feedback;
    }
    if (widget.isNotEmpty) o['widget'] = widget;
    if (accent.isNotEmpty) o['accent'] = accent;
    if (!showName) o['showName'] = false;
    if (!showHierarchy) o['showHierarchy'] = false;
    if (curve != 1) o['curve'] = curve;
    if (filters.isNotEmpty) o['filters'] = filters;
    if (physical) o['physics'] = physics.toJson();
    if (gw > 0 && gh > 0) o['layout'] = {'x': gx, 'y': gy, 'w': gw, 'h': gh};
    switch (kind) {
      case ControlKind.group:
        o['columns'] = columns;
      case ControlKind.pad:
        o
          ..['min'] = min
          ..['max'] = max
          ..['step'] = step
          ..['default'] = def
          ..['x'] = value
          ..['y'] = value2;
      case ControlKind.slider:
        o
          ..['min'] = min
          ..['max'] = max
          ..['step'] = step
          ..['default'] = def
          ..['value'] = value;
        if (unit.isNotEmpty) o['unit'] = unit;
      case ControlKind.toggle:
        o['value'] = value >= 0.5;
      case ControlKind.button:
        break; // never saved down
      case ControlKind.text:
        o['text'] = text;
      case ControlKind.choice:
        o
          ..['choices'] = choices
          ..['value'] = value.toInt();
      case ControlKind.color:
        o['rgb'] = List.of(rgb);
      case ControlKind.points:
        o
          ..['count'] = count
          ..['min'] = min
          ..['max'] = max
          ..['step'] = step
          ..['default'] = def
          ..['points'] = [for (final q in points) List.of(q)];
        if (balls.isNotEmpty) o['balls'] = [for (final b in balls) b.toJson()];
      case ControlKind.multi:
        o
          ..['count'] = count
          ..['min'] = min
          ..['max'] = max
          ..['step'] = step
          ..['default'] = def
          ..['values'] = List.of(multi);
      case ControlKind.adsr:
        o
          ..['max'] = max
          ..['adsr'] = List.of(adsr);
    }
    return o;
  }

  static double _finite(Object? v, double fallback) => numOf(v, fallback);

  static Control fromJson(Json o) {
    final kind = ControlKindInfo.fromKey(strOf(o['kind']));
    final c = Control(kind: kind, name: strOf(o['name'], 'Control'))
      ..id = idOf(o['id'])
      ..key = strOf(o['key'])
      ..group = idOf(o['group'])
      ..span = clampI(intOf(o['span'], 1), 1, 4)
      ..showName = boolOf(o['showName'], true)
      ..showHierarchy = boolOf(o['showHierarchy'], true)
      ..signal = boolOf(o['signal'], false)
      ..readOnly = boolOf(o['readonly'], false)
      ..ownRange = boolOf(o['ownRange'], false);
    final b = mapOf(o['bind']);
    if (strOf(b['param']).isNotEmpty ||
        (kind == ControlKind.points && b.containsKey('scope'))) {
      c
        ..boundScope = idOf(b['scope'])
        ..boundParam = strOf(b['param'])
        ..boundParam2 = strOf(b['param2'])
        ..boundLabel = _cut(strOf(b['label']), 160);
    }
    for (final v in listOf(o['targets'])) {
      final t = mapOf(v);
      if (c.targets.length >= targetsMax || strOf(t['path']).isEmpty) continue;
      c.targets.add(
        Target(
          scope: idOf(t['scope']),
          path: strOf(t['path']),
          outMin: numOf(t['min'], 0),
          outMax: numOf(t['max'], 1),
          curve: clampD(numOf(t['curve'], 1), 0.1, 10),
          axis: intOf(t['axis'], 0) == 1 ? 1 : 0,
        ),
      );
    }
    final fb = intOf(o['feedback'], -1);
    if (fb >= 0 && fb < c.targets.length) c.feedback = fb;
    final po = mapOf(o['physicsOf']);
    if (po.isNotEmpty) {
      c
        ..physTarget = idOf(po['id'])
        ..physKey = _cut(strOf(po['key']), 24)
        ..boundLabel = strOf(o['boundLabel']);
    }
    c
      ..widget = cleanWidget(strOf(o['widget']))
      ..accent = cleanAccent(strOf(o['accent']))
      ..curve = clampD(numOf(o['curve'], 1), 0.1, 10);
    if (kind == ControlKind.slider || kind == ControlKind.toggle) {
      c.filters = [
        for (final f in listOf(o['filters']))
          if (f is Map) mapOf(f),
      ];
    }
    final ph = mapOf(o['physics']);
    if (ph.isNotEmpty) c.physics.apply(ph);
    final l = mapOf(o['layout']);
    if (intOf(l['w'], 0) > 0 && intOf(l['h'], 0) > 0) {
      c.gw = clampI(intOf(l['w'], 1), 1, gridColumns);
      c.gh = clampI(intOf(l['h'], 1), 1, gridRowsMax);
      c.gx = clampI(intOf(l['x'], 0), 0, gridColumns - c.gw);
      c.gy = clampI(intOf(l['y'], 0), 0, gridRowsMax);
    }
    switch (kind) {
      case ControlKind.group:
        c.columns = clampI(intOf(o['columns'], 2), 1, 4);
      case ControlKind.pad:
        c._range(o);
        c.value = clampD(_finite(o['x'], c.def), c.min, c.max);
        c.value2 = clampD(_finite(o['y'], c.def), c.min, c.max);
      case ControlKind.slider:
        c._range(o);
        c.unit = strOf(o['unit']);
        c.value = clampD(_finite(o['value'], c.def), c.min, c.max);
      case ControlKind.toggle:
        c.value = o['value'] == true ? 1 : 0;
      case ControlKind.button:
        break;
      case ControlKind.points:
        c.count = clampI(intOf(o['count'], 3), 1, pointsMax);
        c._range(o, defaultCentered: true);
        final a = listOf(o['points']);
        c.points = List.generate(c.count, (_) => [c.def, c.def]);
        final bl = listOf(o['balls']);
        for (var i = 0; i < c.count && i < bl.length; i++) {
          final ball = Ball(minX: c.min, maxX: c.max, minY: c.min, maxY: c.max)
            ..apply(mapOf(bl[i]));
          c.balls.add(ball);
        }
        if (c.balls.isNotEmpty) {
          while (c.balls.length < c.count) {
            c.balls.add(c.balls.last.clone());
          }
        }
        for (var i = 0; i < c.count; i++) {
          final q = i < a.length ? listOf(a[i]) : const [];
          final r = c.pointRange(i);
          c.points[i] = [
            clampD(
              _finite(q.isNotEmpty ? q[0] : null, (r[0] + r[1]) / 2),
              r[0],
              r[1],
            ),
            clampD(
              _finite(q.length > 1 ? q[1] : null, (r[2] + r[3]) / 2),
              r[2],
              r[3],
            ),
          ];
        }
      case ControlKind.multi:
        c.count = clampI(intOf(o['count'], 8), 2, multiMax);
        c._range(o);
        final a = listOf(o['values']);
        c.multi = List.generate(
          c.count,
          (i) =>
              i < a.length ? clampD(_finite(a[i], c.def), c.min, c.max) : c.def,
        );
      case ControlKind.adsr:
        c.min = 0;
        c.max = clampD(_finite(o['max'], 2), 0.1, 60);
        final a = listOf(o['adsr']);
        const fallback = [0.05, 0.2, 0.7, 0.4];
        for (var i = 0; i < 4; i++) {
          c.adsr[i] = clampD(
            _finite(i < a.length ? a[i] : null, fallback[i]),
            0,
            i == 2 ? 1 : c.max,
          );
        }
      case ControlKind.choice:
        c.choices = [for (final v in listOf(o['choices'])) strOf(v)];
        if (c.choices.isEmpty) c.choices = ['A', 'B'];
        c.value = clampD(
          intOf(o['value'], 0).toDouble(),
          0,
          (c.choices.length - 1).toDouble(),
        );
      case ControlKind.text:
        c.text = _cut(strOf(o['text']), textMax);
      case ControlKind.color:
        final a = listOf(o['rgb']);
        for (var i = 0; i < 3; i++) {
          c.rgb[i] = clampD(_finite(i < a.length ? a[i] : null, 1), 0, 1);
        }
    }
    return c;
  }

  void _range(Json o, {bool defaultCentered = false}) {
    min = _finite(o['min'], 0);
    max = _finite(o['max'], 1);
    if (max <= min) max = min + 1;
    step = clampD(_finite(o['step'], 0.01), 1e-6, math.max(1e-6, max - min));
    final d = defaultCentered ? (min + max) / 2 : min;
    def = clampD(_finite(o['default'], d), min, max);
  }

  static String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;
}
