// A control: a value the operator makes (a slider, a switch, a selector, a button, a color, an envelope, a row of
// sliders, a pad with several points) or a view of a parameter of a device, shown on a page. The model and its JSON are
// pxs-core's (pxs/core/controls/control.h), which reads, bounds and edits it (PxsControls); this class holds it for the screen.
import 'dart:math' as math;

import 'package:pxs_flutter/pxs_flutter.dart' show PxsControls;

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
    this.home = false,
  });

  Physics.of(Json p)
    : this(
        mode: intOf(p['mode'], 0),
        friction: numOf(p['friction'], 5),
        attraction: numOf(p['attraction'], 120),
        tension: numOf(p['tension'], 0),
        wall: numOf(p['wall'], 0.6),
        rate: numOf(p['rate'], 12),
        home: boolOf(p['home'], false),
      );

  static const none = 0, interpolate = 1, massSpring = 2;
  int mode;
  double friction, attraction, tension, wall, rate;
  bool home; // let go of, the number goes back to the control's default

  bool get on => mode != none;

  Physics clone() => Physics(
    mode: mode,
    friction: friction,
    attraction: attraction,
    tension: tension,
    wall: wall,
    rate: rate,
    home: home,
  );

  Json toJson() => {
    'mode': mode,
    'friction': friction,
    'attraction': attraction,
    'tension': tension,
    'wall': wall,
    'rate': rate,
    'home': home,
  };

  @override
  bool operator ==(Object other) =>
      other is Physics &&
      mode == other.mode &&
      friction == other.friction &&
      attraction == other.attraction &&
      tension == other.tension &&
      wall == other.wall &&
      rate == other.rate &&
      home == other.home;

  @override
  int get hashCode =>
      Object.hash(mode, friction, attraction, tension, wall, rate, home);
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

  Ball.of(Json o)
    : this(
        name: strOf(o['name']),
        px: strOf(o['x']),
        py: strOf(o['y']),
        accent: strOf(o['accent']),
        minX: numOf(o['minX'], 0),
        maxX: numOf(o['maxX'], 1),
        minY: numOf(o['minY'], 0),
        maxY: numOf(o['maxY'], 1),
        own: boolOf(o['own'], false),
        physics: Physics.of(mapOf(o['physics'])),
      );

  String name, px, py, accent;
  double minX, maxX, minY, maxY;
  Physics physics;
  bool own; // a physics of its own, over the control's

  /// An address typed for it: an OSC path, or none.
  static String cleanAddress(String a) =>
      a.isEmpty || (a.startsWith('/') && a.length < 200) ? a : '';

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
}

class Control {
  Control({this.kind = ControlKind.slider, this.name = 'Control'});

  static const gridColumns = 12,
      gridRowsMax = 400,
      targetsMax = 32,
      multiMax = 32,
      pointsMax = 16,
      textMax = 4096;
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

  /// A control of a document, whatever it holds: pxs-core reads it and keeps each member within its bounds.
  static Control fromJson(Json o) =>
      Control(kind: ControlKindInfo.fromKey(strOf(o['kind'])))
        .._take(PxsControls.read(o))
        ..showName = boolOf(o['showName'], true)
        ..showHierarchy = boolOf(o['showHierarchy'], true);

  /// What a page changed of its settings.
  void edit(Json props) {
    final pressed = value;
    final labels = {
      for (final t in targets) (t.scope, t.path, t.axis): t.label,
    };
    _take(PxsControls.edit(toJson(), props));
    // what is not kept in a document
    if (kind == ControlKind.button) value = pressed;
    for (final t in targets) {
      t.label = labels[(t.scope, t.path, t.axis)] ?? t.label;
    }
  }

  /// Every member of [o], a control as pxs-core writes it (what it leaves out is the default).
  void _take(Json o) {
    final bind = mapOf(o['bind']),
        physicsOf = mapOf(o['physicsOf']),
        layout = mapOf(o['layout']);
    List<double> numbers(String key) => [
      for (final v in listOf(o[key])) numOf(v, 0),
    ];
    id = idOf(o['id']);
    name = strOf(o['name'], 'Control');
    key = strOf(o['key']);
    group = idOf(o['group']);
    span = intOf(o['span'], 1);
    signal = boolOf(o['signal'], false);
    readOnly = boolOf(o['readonly'], false);
    ownRange = boolOf(o['ownRange'], false);
    boundScope = idOf(bind['scope']);
    boundParam = strOf(bind['param']);
    boundParam2 = strOf(bind['param2']);
    physTarget = idOf(physicsOf['id']);
    physKey = strOf(physicsOf['key']);
    boundLabel = strOf(physTarget != 0 ? o['boundLabel'] : bind['label']);
    targets = [
      for (final t in listOf(o['targets']).map(mapOf))
        Target(
          scope: idOf(t['scope']),
          path: strOf(t['path']),
          outMin: numOf(t['min'], 0),
          outMax: numOf(t['max'], 1),
          curve: numOf(t['curve'], 1),
          axis: intOf(t['axis'], 0),
        ),
    ];
    feedback = intOf(o['feedback'], -1);
    widget = strOf(o['widget']);
    accent = strOf(o['accent']);
    curve = numOf(o['curve'], 1);
    filters = [for (final f in listOf(o['filters'])) mapOf(f)];
    physics = Physics.of(mapOf(o['physics']));
    gx = intOf(layout['x'], 0);
    gy = intOf(layout['y'], 0);
    gw = intOf(layout['w'], 0);
    gh = intOf(layout['h'], 0);
    columns = intOf(o['columns'], 2);
    count = intOf(o['count'], 8);
    min = numOf(o['min'], 0);
    max = numOf(o['max'], 1);
    step = numOf(o['step'], 0.01);
    def = numOf(o['default'], 0);
    unit = strOf(o['unit']);
    choices = [for (final v in listOf(o['choices'])) strOf(v)];
    value = switch (kind) {
      ControlKind.toggle => o['value'] == true ? 1 : 0,
      ControlKind.pad => numOf(o['x'], 0),
      _ => numOf(o['value'], 0),
    };
    value2 = numOf(o['y'], 0);
    if (kind == ControlKind.color) rgb = numbers('rgb');
    if (kind == ControlKind.adsr) adsr = numbers('adsr');
    multi = numbers('values');
    points = [
      for (final q in listOf(o['points']))
        [for (final v in listOf(q)) numOf(v, 0)],
    ];
    balls = [for (final b in listOf(o['balls'])) Ball.of(mapOf(b))];
    text = strOf(o['text']);
  }
}
