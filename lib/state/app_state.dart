// OSCQontrol as a whole: the devices, the page, the engine that plays it, what the operator has selected, the
// preferences, and the interface kept between launches (and opened from / saved to a .oscqontrol file).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/control.dart';
import '../core/filters.dart';
import '../core/json.dart';
import '../core/physics.dart';
import '../core/layout.dart';
import '../core/tree.dart';
import 'devices.dart';
import 'engine.dart';
import 'pro.dart';
import 'store.dart';

/// What a new control is by default: the widget of each type, and the size of each widget.
class Prefs {
  Prefs({
    Map<String, String>? widgets,
    Map<String, List<int>>? sizes,
    this.keepAwake = true,
    this.haptics = true,
    this.sharedPages = true,
    this.deviceOn = true,
    this.webOn = false,
    this.webPin = '',
    this.fitPage = false,
    this.inspectorAlways = true,
    this.physicsWidget = 'knob',
    this.explorerWidgets = false,
    this.sidebarWidth = 340,
  }) : widgets =
           widgets ??
           {
             'float': 'slim',
             'int': 'slim',
             'bool': 'switch',
             'choice': 'buttons',
             'trigger': 'hold',
             'text': 'field',
           },
       sizes = sizes ?? {};

  Map<String, String> widgets;
  Map<String, List<int>> sizes;
  bool keepAwake, haptics, sharedPages, deviceOn, webOn, fitPage;

  /// The explorer shows a working widget on each parameter's row, as the OSCQuery view of pxs-qt does.
  bool explorerWidgets;

  /// The width of the device explorer on a computer, dragged by its edge.
  double sidebarWidth;

  /// The web page: its inspector is there in edit mode (else it opens from a tile), and what a physics setting becomes.
  bool inspectorAlways;
  String physicsWidget;

  /// The code the web page asks (4 to 32 letters or digits); empty: none.
  String webPin;

  static const typeWidgets = <String, List<String>>{
    'float': [
      'vfader',
      'fader',
      'knob',
      'number',
      'slim',
      'vslim',
      'meter',
      'hmeter',
      'readout',
      'graph',
    ],
    'int': [
      'vfader',
      'fader',
      'knob',
      'number',
      'slim',
      'vslim',
      'meter',
      'hmeter',
      'readout',
      'graph',
    ],
    'bool': ['switch', 'led'],
    'choice': ['buttons', 'menu', 'readout'],
    'trigger': ['hold', 'tap'],
    'text': ['field', 'readout'],
  };

  (int, int) sizeFor(String widget, ControlKind kind) {
    final s = sizes[widget];
    if (s != null && s.length == 2) {
      return (clampI(s[0], 1, 12), clampI(s[1], 1, 40));
    }
    return Control.defaultSize(widget, kind);
  }

  Json toJson() => {
    'widgets': widgets,
    'sizes': sizes,
    'keepAwake': keepAwake,
    'haptics': haptics,
    'sharedPages': sharedPages,
    'deviceOn': deviceOn,
    'webOn': webOn,
    'webPin': webPin,
    'fitPage': fitPage,
    'inspectorAlways': inspectorAlways,
    'physicsWidget': physicsWidget,
    'explorerWidgets': explorerWidgets,
    'sidebarWidth': sidebarWidth,
  };

  static Prefs fromJson(Json o) {
    final p = Prefs();
    final w = mapOf(o['widgets']);
    for (final e in typeWidgets.entries) {
      final v = strOf(w[e.key]);
      if (e.value.contains(v)) p.widgets[e.key] = v;
    }
    final s = mapOf(o['sizes']);
    for (final e in s.entries) {
      final a = listOf(e.value);
      if (a.length == 2) p.sizes[e.key] = [intOf(a[0], 1), intOf(a[1], 1)];
    }
    p.keepAwake = boolOf(o['keepAwake'], true);
    p.haptics = boolOf(o['haptics'], true);
    p.sharedPages = boolOf(o['sharedPages'], true);
    p.deviceOn = boolOf(o['deviceOn'], true);
    p.webOn = boolOf(o['webOn'], false);
    p.webPin = strOf(o['webPin']);
    p.fitPage = boolOf(o['fitPage'], false);
    p.explorerWidgets = boolOf(o['explorerWidgets'], false);
    p.sidebarWidth = clampD(numOf(o['sidebarWidth'], 340), 260, 560);
    p.inspectorAlways = boolOf(o['inspectorAlways'], true);
    final pw = strOf(o['physicsWidget']);
    if (typeWidgets['float']!.contains(pw)) p.physicsWidget = pw;
    return p;
  }
}

class AppState extends ChangeNotifier {
  /// [pro]: the purchase that lifts the limit of widgets. Without one (tests, tools) there is no limit.
  AppState({this.pro}) {
    store = Store();
    devices = DeviceManager();
    engine = Engine(devices, store);
    engine.onLocked = requestPaywall;
    pro?.addListener(_applyLimit);
    _applyLimit();
    store.addListener(_storeChanged);
    store.onChanged = _scheduleSave;
    devices.addListener(_devicesChanged);
    devices.referenced = referenced;
  }

  // The explorer, as it was left: what is unfolded and where the list was scrolled to.
  final Set<String> explorerOpen = {}; // "scope:path" of the nodes
  final Set<int> explorerDevicesOpen = {};
  bool explorerAutoOpened = false;
  double explorerScroll = 0;

  final ProState? pro;

  /// The screen that offers the purchase (set by the shell: it needs a context).
  void Function()? onPaywall;

  void requestPaywall() => onPaywall?.call();

  bool get unlocked => pro == null || pro!.owned;

  void _applyLimit() {
    final limit = unlocked ? null : Store.freeWidgets;
    if (store.widgetLimit == limit) return;
    store.widgetLimit = limit;
    engine.bumpAll(); // the tiles show or lose their padlock
    notifyListeners();
  }

  /// Room for [n] more widgets, else the paywall opens.
  bool room(int n) {
    if (n <= 0 || store.canAdd(n)) return true;
    requestPaywall();
    return false;
  }

  late final Store store;
  late final DeviceManager devices;
  late final Engine engine;
  Prefs prefs = Prefs();

  // what the operator is doing
  bool editing = false;
  bool phoneLayout = false; // a narrow screen: new tiles are wider so that a finger can play them
  bool multiSelect =
      false; // a tap adds to the selection instead of replacing it
  int pageId = 0; // the page shown (a top-level group's id; 0: the controls that are on no page)
  final Set<int> selected = {};
  List<Control> clipboard = [];
  // OSCQontrol's own OSCQuery device (oscqontrol_device.dart tells)
  String selfName = '';
  int selfHttp = 0, selfOsc = 0;

  /// Why the device is not announced on the network (Bonjour refused it), empty when it is, or when it is not running.
  String selfAnnounceError = '';

  /// What the web page is doing (desktop only): where to open it, or why it is not served. Empty: not on this platform.
  String webStatus = '';

  /// The addresses the page is served on (`http://192.168.1.20:47800/`), empty when it is not served.
  List<String> webUrls = const [];

  void setWebStatus(String text, {List<String> urls = const []}) {
    if (webStatus == text && listEquals(webUrls, urls)) return;
    webStatus = text;
    webUrls = urls;
    notifyListeners();
  }

  /// What to do when the app comes back to the front (the network may have changed).
  final List<Future<void> Function()> resumeHooks = [];
  String notice = '';
  int noticeSerial = 0;

  /// Something to tell the operator (shown for a moment).
  void say(String text) {
    notice = text;
    noticeSerial++;
    notifyListeners();
  }

  // ---- reacting

  int _seenRevision = -1;

  void _storeChanged() {
    if (store.revision != _seenRevision) {
      _seenRevision = store.revision;
      engine.reindex();
      _keepPageValid();
    }
    notifyListeners();
  }

  int _deviceCount = -1;

  void _devicesChanged() {
    if (devices.devices.length != _deviceCount) {
      _deviceCount = devices.devices.length;
      _scheduleSave(); // the list of devices that are kept changed
    }
    notifyListeners();
  }

  void _keepPageValid() {
    final pages = pagesOf(store.controls);
    if (pages.isEmpty) {
      pageId = 0;
    } else if (!pages.any((p) => p.id == pageId)) {
      pageId = pages.first.id;
    }
    selected.removeWhere((id) => store.byId(id) == null);
  }

  bool referenced(int device) {
    for (final c in store.controls) {
      if (c.boundScope == device && c.bound) return true;
      if (c.targets.any((t) => t.scope == device)) return true;
    }
    for (final v in store.views) {
      for (final c in v.controls) {
        if (c.boundScope == device && c.bound) return true;
        if (c.targets.any((t) => t.scope == device)) return true;
      }
    }
    return false;
  }

  List<PageRef> get pages => pagesOf(store.controls);

  void showPage(int id) {
    if (pageId == id) return;
    pageId = id;
    selected.clear();
    notifyListeners();
  }

  void setEditing(bool on) {
    if (editing == on) return;
    editing = on;
    if (!on) {
      selected.clear();
      multiSelect = false;
    }
    notifyListeners();
  }

  void select(int id, {bool additive = false}) {
    if (!additive) selected.clear();
    if (!selected.add(id) && additive) selected.remove(id);
    notifyListeners();
  }

  void selectOnly(Set<int> ids) {
    if (ids.length == selected.length && selected.containsAll(ids)) return;
    selected
      ..clear()
      ..addAll(ids);
    notifyListeners();
  }

  void setMultiSelect(bool on) {
    multiSelect = on;
    notifyListeners();
  }

  void selectAll() {
    selected
      ..clear()
      ..addAll(pageItems(store.controls, pageId).map((c) => c.id));
    notifyListeners();
  }

  void clearSelection() {
    if (selected.isEmpty) return;
    selected.clear();
    notifyListeners();
  }

  // ---- making controls from what the devices offer

  String _deviceName(int scope) => devices.device(scope)?.name ?? '';

  String _label(int scope, String path) => '${_deviceName(scope)}:$path';

  // The widgets shown on the explorer's rows are not on the page: their ids are negative, so the engine keeps their
  // state apart from the page's controls, one for each parameter.
  final Map<String, int> _inlineIds = {};

  /// A control to show a parameter by in the explorer's row, with the widget the page would give it.
  Control? inlineControl(int scope, String path) {
    final c = controlFor(scope, path);
    if (c == null) return null;
    c.id = -_inlineIds.putIfAbsent('$scope:$path', () => _inlineIds.length + 1);
    return c;
  }

  /// A control that is a view of this parameter. null: it has no such parameter, or not one a control can show.
  Control? controlFor(int scope, String path, {String widget = ''}) {
    final node = devices.node(scope, path);
    final info = node?.toParamInfo();
    if (node == null || info == null) return null;
    final c = Control(name: info.label.isEmpty ? node.name : info.label)
      ..boundScope = scope
      ..boundParam = path
      ..boundLabel = _label(scope, path)
      ..readOnly = !info.canWrite || info.signal
      ..signal = info.signal;
    switch (info.type) {
      case ParamType.float:
      case ParamType.int:
        c
          ..kind = ControlKind.slider
          ..min = info.min
          ..max = info.max
          ..step = info.step
          ..unit = info.unit
          ..def = info.defaultValue is num
              ? clampD(
                  (info.defaultValue as num).toDouble(),
                  info.min,
                  info.max,
                )
              : info.min;
        c.value = devices.number(scope, path) ?? c.def;
        c.widget = _widgetOr(
          widget,
          info.canWrite
              ? prefs.widgets[info.type == ParamType.int ? 'int' : 'float'] ??
                    'slim'
              : 'meter',
          ControlKind.slider,
        );
      case ParamType.bool:
        c.kind = ControlKind.toggle;
        c.widget = _widgetOr(
          widget,
          info.canWrite ? prefs.widgets['bool'] ?? 'switch' : 'led',
          ControlKind.toggle,
        );
      case ParamType.choice:
        c
          ..kind = ControlKind.choice
          ..choices = List.of(info.choices);
        c.widget = _widgetOr(
          widget,
          info.canWrite ? prefs.widgets['choice'] ?? 'buttons' : 'readout',
          ControlKind.choice,
        );
      case ParamType.trigger:
        c.kind = ControlKind.button;
        c.widget = info.canWrite
            ? _widgetOr(
                widget,
                prefs.widgets['trigger'] ?? 'hold',
                ControlKind.button,
              )
            : 'led'; // a signal: a lamp
      case ParamType.text:
        c.kind = ControlKind.text;
        c.widget = _widgetOr(
          widget,
          info.canWrite ? prefs.widgets['text'] ?? 'field' : 'readout',
          ControlKind.text,
        );
        c.text = engine.textOf(c);
    }
    return c;
  }

  String _widgetOr(String asked, String fallback, ControlKind kind) {
    final choices = Control.widgetChoices[kind] ?? const [];
    if (asked.isNotEmpty && choices.contains(asked)) return asked;
    return choices.contains(fallback) ? fallback : '';
  }

  /// The widgets a parameter can be shown with, the default first.
  List<String> widgetsFor(int scope, String path) {
    final info = devices.info(scope, path);
    if (info == null) return const [];
    if (info.type == ParamType.text) {
      return info.canWrite ? const ['field', 'readout'] : const ['readout'];
    }
    const views = ['meter', 'hmeter', 'readout', 'graph'];
    if (info.isNumber) {
      const out = ['vfader', 'fader', 'knob', 'number', 'slim', 'vslim'];
      return info.canWrite ? [...out, ...views] : [...views, ...out];
    }
    if (info.type == ParamType.choice) {
      return info.canWrite
          ? const ['buttons', 'menu', 'readout']
          : const ['readout'];
    }
    if (info.type == ParamType.trigger) {
      return info.canWrite ? const ['hold', 'tap'] : const ['led'];
    }
    return info.canWrite ? const ['switch', 'led'] : const ['led'];
  }

  int _sized(Control c) {
    var (w, h) = prefs.sizeFor(c.widgetName, c.kind);
    if (c.kind != ControlKind.group && !prefs.sizes.containsKey(c.widgetName)) {
      (w, h) = Control.phoneSize(c.widgetName, w, h);
      if (!phoneLayout) {
        w = math.max(
          2,
          (w / 2).ceil(),
        ); // a tablet: the same touch sizes, half as wide in cells
      }
    }
    c
      ..gw = w
      ..gh = h;
    return 0;
  }

  /// Puts a parameter on the page. Returns the control's id (0: not possible).
  int addParam(
    int scope,
    String path, {
    String widget = '',
    int? page,
    (int, int)? at,
  }) {
    final c = controlFor(scope, path, widget: widget);
    if (c == null || !room(1)) return 0;
    _sized(c);
    store.checkpoint();
    final id = store.add(c, page: page ?? pageId, at: at);
    store.changed();
    return id;
  }

  /// A pad over two numeric parameters of one device.
  int addPad(
    int scope,
    String pathX,
    String pathY, {
    int? page,
    (int, int)? at,
  }) {
    final ix = devices.info(scope, pathX), iy = devices.info(scope, pathY);
    if (ix == null || iy == null || !ix.isNumber || !iy.isNumber) return 0;
    if (!room(1)) return 0;
    final c = Control(kind: ControlKind.pad, name: '${ix.label} / ${iy.label}')
      ..boundScope = scope
      ..boundParam = pathX
      ..boundParam2 = pathY
      ..boundLabel = '${_label(scope, pathX)} / $pathY'
      ..min = 0
      ..max = 1
      ..step = 0.001
      ..def = 0.5
      ..value = 0.5
      ..value2 = 0.5
      ..gw = 4
      ..gh = 4
      ..readOnly = !ix.canWrite || !iy.canWrite;
    store.checkpoint();
    final id = store.add(c, page: page ?? pageId, at: at);
    store.changed();
    return id;
  }

  /// A pad of balls over numeric parameters of one device: each pair (X, Y) is a ball.
  int addBalls(int scope, List<String> paths, {int? page, (int, int)? at}) {
    final nums = [for (final p in paths) ?devices.info(scope, p)];
    if (nums.length != paths.length ||
        paths.length < 2 ||
        nums.any((i) => !i.isNumber)) {
      return 0;
    }
    if (!room(1)) return 0;
    final count = (paths.length ~/ 2).clamp(1, Control.pointsMax);
    final c = Control(kind: ControlKind.points, name: 'Balls')
      ..boundScope = scope
      ..count = count
      ..min = 0
      ..max = 1
      ..step = 0.001
      ..def = 0.5
      ..gw = phoneLayout ? 8 : 4
      ..gh = phoneLayout ? 6 : 4;
    for (var i = 0; i < count; i++) {
      final ix = nums[2 * i], iy = nums[2 * i + 1];
      c.balls.add(
        Ball(
          name: '${ix.label} / ${iy.label}',
          px: paths[2 * i],
          py: paths[2 * i + 1],
          minX: ix.min,
          maxX: ix.max,
          minY: iy.min,
          maxY: iy.max,
        ),
      );
      c.points.add([(ix.min + ix.max) / 2, (iy.min + iy.max) / 2]);
    }
    c.readOnly = nums.any((i) => !i.canWrite);
    store.checkpoint();
    final id = store.add(c, page: page ?? pageId, at: at);
    store.changed();
    return id;
  }

  /// One control that sends its value to several parameters, each in its own range: kind slider, switch, button (a scene) or hold.
  int addMacro(
    List<(int, String)> targets,
    String kind, {
    int? page,
    (int, int)? at,
  }) {
    if (!room(1)) return 0;
    final c =
        Control(
            kind: kind == 'switch'
                ? ControlKind.toggle
                : (kind == 'button' || kind == 'hold'
                      ? ControlKind.button
                      : ControlKind.slider),
            name: 'Macro',
          )
          ..min = 0
          ..max = 1
          ..step = 0.01;
    if (kind == 'button') c.widget = 'tap';
    if (kind == 'hold') c.widget = 'hold';
    for (final (scope, path) in targets) {
      final t = makeTarget(scope, path);
      if (t != null && c.targets.length < Control.targetsMax) c.targets.add(t);
    }
    if (c.targets.isEmpty) return 0;
    _sized(c);
    if (c.kind == ControlKind.slider && c.widget.isEmpty) c.widget = 'fader';
    if (c.kind == ControlKind.slider) {
      c
        ..gw = 4
        ..gh = 1;
    }
    store.checkpoint();
    final id = store.add(c, page: page ?? pageId, at: at);
    store.changed();
    return id;
  }

  /// The parameter as a target: its own range to begin with.
  Target? makeTarget(int scope, String path) {
    final info = devices.info(scope, path);
    if (info == null || !info.canWrite || info.type == ParamType.text) {
      return null;
    }
    final t = Target(scope: scope, path: path, label: _label(scope, path));
    if (info.isNumber) {
      t
        ..outMin = info.min
        ..outMax = info.max > info.min ? info.max : info.min + 1;
    } else if (info.type == ParamType.choice) {
      t.outMax = (info.choices.length - 1).clamp(0, 1 << 20).toDouble();
    }
    return t;
  }

  /// More parameters for a macro; how many were added.
  int addToMacro(int id, List<(int, String)> targets) {
    final c = store.byId(id);
    if (c == null || !c.macro) return 0;
    store.checkpoint();
    var n = 0;
    for (final (scope, path) in targets) {
      if (c.targets.length >= Control.targetsMax ||
          c.targets.any((t) => t.scope == scope && t.path == path)) {
        continue;
      }
      final t = makeTarget(scope, path);
      if (t != null) {
        c.targets.add(t);
        n++;
      }
    }
    store.changed();
    return n;
  }

  /// A tile that is a view of one address talks to another, keeping its place, widget and filters.
  String retarget(int id, int scope, String path) {
    final c = store.byId(id);
    if (c == null ||
        c.macro ||
        c.boundParam.isEmpty ||
        c.kind == ControlKind.pad) {
      return 'This tile cannot change its address';
    }
    final info = devices.info(scope, path);
    if (info == null) return 'Nothing to talk to there';
    final ok = switch (c.kind) {
      ControlKind.slider => info.isNumber,
      ControlKind.toggle => info.type == ParamType.bool,
      ControlKind.choice => info.type == ParamType.choice,
      // an action and a signal are not the same thing: a button, a lamp
      ControlKind.button =>
        info.type == ParamType.trigger && info.canWrite != c.signal,
      ControlKind.text => info.type == ParamType.text,
      _ => false,
    };
    if (!ok) return 'That address is not a ${c.kind.title.toLowerCase()}';
    store.checkpoint();
    c
      ..boundScope = scope
      ..boundParam = path
      ..boundLabel = _label(scope, path)
      ..name = info.label;
    if (c.kind == ControlKind.slider && !c.ownRange) {
      c
        ..min = info.min
        ..max = info.max
        ..step = info.step;
    }
    if (c.kind == ControlKind.choice) c.choices = List.of(info.choices);
    store.changed();
    engine.syncBound();
    return 'Now talks to ${info.label}';
  }

  /// A tile that is a view of one address becomes a multi-target control (that address is its first target and gives the feedback).
  bool toMulti(int id) {
    final c = store.byId(id);
    if (c == null ||
        c.macro ||
        c.boundParam.isEmpty ||
        c.kind == ControlKind.pad ||
        c.kind == ControlKind.points) {
      return false;
    }
    final t = makeTarget(c.boundScope, c.boundParam);
    if (t == null) return false;
    store.checkpoint();
    if (c.kind == ControlKind.slider && c.ownRange) {
      t
        ..outMin = c.min
        ..outMax = c.max;
    }
    c
      ..targets = [t]
      ..feedback = 0
      ..boundParam = ''
      ..boundScope = 0
      ..boundParam2 = ''
      ..boundLabel = ''
      ..readOnly = false
      ..signal = false;
    if (c.kind == ControlKind.slider) {
      c
        ..min = 0
        ..max = 1
        ..step = 0.01
        ..unit = ''
        ..ownRange = false;
    }
    store.changed();
    return true;
  }

  /// The parameters under a node a control can show. A message of several values, asked for itself: each of them.
  List<RemoteNode> _under(Device d, RemoteNode n) {
    if (n.isMulti && n.children.keys.every((k) => k.startsWith('#'))) {
      return [
        for (final c in n.children.values)
          if (c.toParamInfo() != null) c,
      ];
    }
    return [
      for (final l in d.tree.leaves(n))
        if (l.toParamInfo() != null) l,
    ];
  }

  /// How many controls a node of a namespace makes.
  int countNode(int scope, String path) {
    final d = devices.device(scope);
    final n = d?.tree.find(path);
    return d == null || n == null ? 0 : _under(d, n).length;
  }

  /// A node: all the controls it holds, in a section of the page, or in a page of their own. How many were added.
  int addNode(int scope, String path, {required bool asPage, int? page}) {
    final on = page ?? pageId;
    final d = devices.device(scope);
    final n = d?.tree.find(path);
    if (d == null || n == null) return 0;
    final leaves = _under(d, n);
    if (leaves.isEmpty) return 0;
    // all or nothing: no section with two tiles in it
    if (!room(math.min(leaves.length, 300))) return 0;
    store.checkpoint();
    var parent = on;
    int? section;
    final title = n.name.isEmpty ? d.name : n.name;
    if (asPage) {
      parent = store.addPage(title);
    } else {
      section = store.addSection(on, title);
    }
    var count = 0;
    for (final l in leaves.take(300)) {
      final c = controlFor(scope, l.path);
      if (c == null) continue;
      _sized(c);
      // in a section the tiles belong to it: they move, copy and go with it
      store.add(c, page: parent, group: section);
      count++;
    }
    store.changed();
    if (asPage) pageId = parent;
    return count;
  }

  /// A slider for one physics setting of a control, beside it. Its id (0: not possible).
  int addPhysics(int target, String key) {
    final t = store.byId(target);
    if (t == null) return 0;
    final c = physicsControl(t, key);
    if (c == null || !room(1)) return 0;
    c.widget = prefs.physicsWidget;
    _sized(c);
    store.checkpoint();
    final id = store.add(c, page: topOf(store.index, t), group: t.group);
    store.changed();
    return id;
  }

  // ---- editing

  /// Moves, resizes: places = id -> (x, y, w, h).
  void setLayouts(Map<int, (int, int, int, int)> places) {
    for (final e in places.entries) {
      final c = store.byId(e.key);
      if (c == null) continue;
      c
        ..gx = e.value.$1
        ..gy = e.value.$2
        ..gw = e.value.$3
        ..gh = e.value.$4;
    }
    store.changed();
  }

  void update(int id, void Function(Control c) change, {String coalesce = ''}) {
    final c = store.byId(id);
    if (c == null) return;
    store.checkpoint(coalesce.isEmpty ? '' : '$coalesce:$id');
    change(c);
    if (c.kind == ControlKind.slider || c.kind == ControlKind.toggle) {
      c.filters = cleanFilters(c.filters);
    }
    store.changed();
    engine.bump(id);
  }

  void removeSelected() {
    if (selected.isEmpty) return;
    store.checkpoint();
    final n = store.remove(selected);
    selected.clear();
    store.changed();
    say(n == 1 ? 'Removed' : 'Removed $n controls');
  }

  void removeControl(int id) {
    store.checkpoint();
    store.remove([id]);
    selected.remove(id);
    store.changed();
  }

  void duplicateSelected() {
    if (selected.isEmpty) return;
    final more = store.controls
        .where(
          (c) =>
              store.withChildren(selected).contains(c.id) && Store.isWidget(c),
        )
        .length;
    if (!room(more)) return;
    store.checkpoint();
    final copies = store.copies(selected, dx: 0, dy: 2);
    final items = layoutOf(pageItems(store.controls, pageId), store.sizeOf);
    final mine = <Placed>[];
    for (final c in copies) {
      c.name = c.name;
      store.controls.add(c);
      mine.add(Placed(c, c.gx, c.gy, c.gw, c.gh));
    }
    resolveLayout([...items, ...mine], mine);
    for (final p in [...items, ...mine]) {
      p.c
        ..gx = p.x
        ..gy = p.y
        ..gw = p.w
        ..gh = p.h;
    }
    keyAll(store.controls);
    selected
      ..clear()
      ..addAll(copies.map((c) => c.id));
    store.changed();
  }

  void copySelected({bool cut = false}) {
    if (selected.isEmpty) return;
    final ids = store.withChildren(selected);
    clipboard = [
      for (final c in store.controls)
        if (ids.contains(c.id)) c.clone(),
    ];
    if (cut) {
      store.checkpoint();
      store.remove(selected);
      selected.clear();
      store.changed();
    }
    say(cut ? 'Cut' : 'Copied');
  }

  void paste({int? page}) {
    final on = page ?? pageId;
    if (clipboard.isEmpty) return;
    if (!room(clipboard.where(Store.isWidget).length)) return;
    store.checkpoint();
    final map = <int, int>{};
    final fresh = <Control>[];
    for (final c in clipboard) {
      final n = c.clone();
      n.id = store.nextId++;
      map[c.id] = n.id;
      fresh.add(n);
    }
    final items = layoutOf(pageItems(store.controls, on), store.sizeOf);
    final mine = <Placed>[];
    for (final n in fresh) {
      n.group = map[n.group] ?? on;
      n.physTarget = map[n.physTarget] ?? n.physTarget;
      store.controls.add(n);
      mine.add(Placed(n, n.gx, n.gy, n.gw > 0 ? n.gw : 2, n.gh > 0 ? n.gh : 1));
    }
    resolveLayout([...items, ...mine], mine);
    for (final p in [...items, ...mine]) {
      p.c
        ..gx = p.x
        ..gy = p.y
        ..gw = p.w
        ..gh = p.h;
    }
    keyAll(store.controls);
    selected
      ..clear()
      ..addAll(fresh.map((c) => c.id));
    store.changed();
  }

  void undo() {
    if (store.undo()) say('Undone');
  }

  void redo() {
    if (store.redo()) say('Redone');
  }

  int addPage([String name = '']) {
    store.checkpoint();
    final id = store.addPage(name);
    store.changed();
    pageId = id;
    notifyListeners();
    return id;
  }

  void removePage(int id) {
    store.checkpoint();
    store.removePage(id);
    store.changed();
  }

  void renamePage(int id, String name) {
    store.checkpoint();
    store.renamePage(id, name);
    store.changed();
  }

  void clearPage(int id) {
    store.checkpoint();
    store.clearPage(id);
    store.changed();
  }

  void newInterface() {
    store.checkpoint();
    store.controls.clear();
    store.views.clear();
    store.activeView = '';
    final p = store.addPage('Page 1');
    store.changed();
    pageId = p;
    notifyListeners();
  }

  // ---- the interface as a document

  Json _interfaceJson(List<Control> controls) {
    final devs = <int>{};
    for (final c in controls) {
      if (c.boundScope != 0 && c.bound) devs.add(c.boundScope);
      for (final t in c.targets) {
        devs.add(t.scope);
      }
    }
    return {
      'format': 'oscqontrol',
      'version': 1,
      'devices': [for (final id in devs) ?devices.device(id)?.toJson()],
      'controls': [for (final c in controls) c.toJson()],
    };
  }

  Json toDocument() {
    final o = _interfaceJson(store.controls);
    o['views'] = [
      for (final v in store.views)
        {..._interfaceJson(v.controls), 'name': v.name},
    ];
    o['view'] = store.activeView;
    return o;
  }

  /// Controls of a document, their devices made here. null: it is not a OSCQontrol interface.
  (List<Control>, List<int>)? _parse(Json o, Map<int, int> scopes) {
    if (strOf(o['format']) != 'oscqontrol') return null;
    final list = listOf(o['controls']);
    if (list.length > 5000) return null;
    for (final v in listOf(o['devices'])) {
      final d = mapOf(v);
      final saved = idOf(d['id']);
      if (saved == 0) continue;
      final id = devices.adopt(d);
      if (id != 0) scopes[saved] = id;
    }
    final out = <Control>[];
    var high = 0;
    for (final v in list) {
      if (v is! Map) continue;
      final c = Control.fromJson(mapOf(v));
      if (c.bound) {
        final s = scopes[c.boundScope];
        if (s == null) continue;
        c.boundScope = s;
      }
      c.targets.removeWhere((t) => !scopes.containsKey(t.scope));
      for (final t in c.targets) {
        t.scope = scopes[t.scope]!;
      }
      if (c.targets.isEmpty) c.feedback = -1;
      if (c.id > high) high = c.id;
      out.add(c);
    }
    final ids = <int>{};
    for (final c in out) {
      if (c.id == 0 || !ids.add(c.id)) {
        c.id = ++high;
        ids.add(c.id);
      }
    }
    keyAll(out);
    tidyGroups(out);
    return (out, scopes.values.toList());
  }

  /// Replaces the page with a document. Returns an error, or null.
  String? loadDocument(Json o) {
    final scopes = <int, int>{};
    final main = _parse(o, scopes);
    if (main == null) return 'Not a OSCQontrol interface';
    final views = <ViewDoc>[];
    for (final v in listOf(o['views'])) {
      final d = mapOf(v);
      final name = strOf(d['name']);
      final p = _parse(d, scopes);
      if (name.isEmpty || p == null) continue;
      views.add(ViewDoc(name, p.$1));
    }
    store.replace(main.$1, views, strOf(o['view']));
    for (final id in scopes.values) {
      final d = devices.device(id);
      if (d != null &&
          d.kind == DeviceKind.query &&
          d.state != DeviceState.ready) {
        devices.open(id);
      }
    }
    _keepPageValid();
    engine.reindex();
    engine.syncBound();
    notifyListeners();
    return null;
  }

  String exportText() =>
      const JsonEncoder.withIndent('  ').convert(toDocument());

  // ---- kept between launches

  Timer? _saveTimer;
  File? _file;
  bool loaded = false;

  Future<File> _store() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return _file ??= File('${dir.path}/last.oscqontrol');
  }

  void _scheduleSave() {
    if (!loaded) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), saveNow);
  }

  Future<void> saveNow() async {
    try {
      final f = await _store();
      final doc = toDocument()
        ..['prefs'] = prefs.toJson()
        ..['knownDevices'] = [
          for (final d in devices.devices)
            if (d.kind == DeviceKind.osc || d.manual) d.toJson(),
        ]
        ..['page'] =
            pages.where((p) => p.id == pageId).map((p) => p.name).firstOrNull ??
            '';
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(doc), flush: true);
      await tmp.rename(f.path);
    } on Object catch (e) {
      debugPrint('OSCQontrol: could not save the interface: $e');
    }
  }

  Future<void> load() async {
    try {
      final f = await _store();
      if (await f.exists()) {
        final o = mapOf(jsonDecode(await f.readAsString()));
        prefs = Prefs.fromJson(mapOf(o['prefs']));
        final error = loadDocument(o);
        if (error != null) throw FormatException(error);
        for (final v in listOf(o['knownDevices'])) {
          final d = mapOf(v);
          final id = devices.adopt(d);
          final dev = devices.device(id);
          if (dev != null && dev.kind == DeviceKind.query) {
            dev
              ..manual = true
              ..online = true;
            if (dev.state != DeviceState.ready) devices.open(id);
          }
        }
        final last = strOf(o['page']);
        final match = pages.where((p) => p.name == last).firstOrNull;
        if (match != null) pageId = match.id;
      }
    } on Object catch (e) {
      debugPrint('OSCQontrol: could not read the last interface: $e');
      await _putAside();
    }
    if (store.controls.isEmpty && store.views.isEmpty) {
      final p = store.addPage('Page 1');
      store.changed();
      pageId = p;
    }
    loaded = true;
    _keepPageValid();
    engine.reindex();
    notifyListeners();
  }

  /// The interface that could not be read is kept under another name: the next save would write over it.
  Future<void> _putAside() async {
    try {
      final f = await _store();
      if (!await f.exists()) return;
      final kept = '${f.parent.path}/unreadable.oscqontrol';
      await f.copy(kept);
      say('The last interface could not be read. It is kept in $kept');
    } on Object catch (e) {
      debugPrint('OSCQontrol: could not keep the unreadable interface: $e');
    }
  }

  /// A device was renamed, or its addresses changed: kept for the next launch.
  void keepDevices() => _scheduleSave();

  void setPrefs(Prefs p) {
    prefs = p;
    notifyListeners();
    _scheduleSave();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    engine.dispose();
    devices.shutdown();
    super.dispose();
  }
}
