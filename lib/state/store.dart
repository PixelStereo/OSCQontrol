// The page of controls and what is done to it: add, move, remove, undo, copy, views. Pure model, no devices.
import 'package:flutter/foundation.dart';

import '../core/control.dart';
import '../core/layout.dart';

/// A whole layout (its controls) kept under a name.
class ViewDoc {
  ViewDoc(this.name, this.controls);
  String name;
  List<Control> controls;
}

class Store extends ChangeNotifier {
  List<Control> controls = [];
  final List<ViewDoc> views = [];
  String activeView = '';
  int nextId = 1;
  int revision =
      0; // changes with every change of the page (layout or settings)
  int viewsRevision = 0;

  final List<List<Control>> _undo = [], _redo = [];
  String _lastKey = '';
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _undoMax = 80;

  /// Something changed that is to be kept (a listener saves).
  VoidCallback? onChanged;

  /// How many widgets the page may hold (a section or a page is not one): null is no limit (the app is unlocked).
  /// Past it, a layout that was loaded keeps all its widgets, only the first ones answer to a hand.
  int? widgetLimit;

  /// What the free app holds.
  static const freeWidgets = 5;

  static bool isWidget(Control c) => !c.isGroup;

  int get widgetCount => controls.where(isWidget).length;

  /// Room for [n] more widgets.
  bool canAdd(int n) => widgetLimit == null || widgetCount + n <= widgetLimit!;

  /// A widget answers to a hand and to the network when it is among the first [widgetLimit] of the page, in order.
  bool isActive(Control c) {
    final limit = widgetLimit;
    if (limit == null || !isWidget(c)) return true;
    var seen = 0;
    for (final x in controls) {
      if (!isWidget(x)) continue;
      if (x.id == c.id) return seen < limit;
      if (++seen >= limit) return false;
    }
    return true;
  }

  Control? byId(int id) {
    for (final c in controls) {
      if (c.id == id) return c;
    }
    return null;
  }

  Map<int, Control> get index => {for (final c in controls) c.id: c};

  // ---- undo

  List<Control> _snapshot() => [for (final c in controls) c.clone()];

  /// Call before a change. Changes with the same [key] within a second are one step (a slider dragged in the inspector).
  void checkpoint([String key = '']) {
    if (_held) return;
    final now = DateTime.now();
    if (key.isNotEmpty &&
        key == _lastKey &&
        now.difference(_lastAt).inMilliseconds < 1200) {
      _lastAt = now;
      return;
    }
    _lastKey = key;
    _lastAt = now;
    _undo.add(_snapshot());
    if (_undo.length > _undoMax) _undo.removeAt(0);
    _redo.clear();
  }

  bool _held = false;

  /// Everything [body] changes is one step to undo.
  T oneStep<T>(T Function() body) {
    checkpoint();
    _held = true;
    try {
      return body();
    } finally {
      _held = false;
    }
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(_snapshot());
    controls = _undo.removeLast();
    _lastKey = '';
    changed();
    return true;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_snapshot());
    controls = _redo.removeLast();
    _lastKey = '';
    changed();
    return true;
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
    _lastKey = '';
  }

  /// Tells the listeners without recording anything.
  void touch() {
    revision++;
    notifyListeners();
  }

  /// After any change: the active view follows the page, and everything listening is told.
  void changed() {
    revision++;
    if (activeView.isNotEmpty) {
      for (final v in views) {
        if (v.name == activeView) v.controls = _snapshot();
      }
    }
    notifyListeners();
    onChanged?.call();
  }

  // ---- controls

  (int, int) sizeOf(Control c) {
    if (c.gw > 0 && c.gh > 0) return (c.gw, c.gh);
    return Control.defaultSize(c.widgetName, c.kind);
  }

  /// Adds a control: placed on [page] at [at], else in the first free place there. Returns its id.
  int add(Control c, {int page = 0, int? group, (int, int)? at}) {
    c.id = nextId++;
    if (group != null) {
      c.group = group;
    } else if (page != 0 && c.group == 0) {
      c.group = page;
    }
    final (dw, dh) = Control.defaultSize(c.widgetName, c.kind);
    final w = c.gw > 0 ? c.gw : dw, h = c.gh > 0 ? c.gh : dh;
    final items = layoutOf(pageItems(controls, page), sizeOf);
    c
      ..gw = w
      ..gh = h;
    if (at != null) {
      c
        ..gx = at.$1.clamp(0, Control.gridColumns - w)
        ..gy = at.$2 < 0 ? 0 : at.$2;
      final mine = Placed(c, c.gx, c.gy, c.gw, c.gh);
      resolveLayout([...items, mine], [mine]);
      _write(items);
      c
        ..gx = mine.x
        ..gy = mine.y;
    } else {
      final (x, y) = freeSpot(items, w, h);
      c
        ..gx = x
        ..gy = y;
    }
    controls.add(c);
    keyAll(controls);
    return c.id;
  }

  void _write(List<Placed> items) {
    for (final p in items) {
      p.c
        ..gx = p.x
        ..gy = p.y
        ..gw = p.w
        ..gh = p.h;
    }
  }

  /// The ids of a group and of everything it holds.
  Set<int> withChildren(Iterable<int> ids) {
    final out = <int>{...ids};
    var grew = true;
    while (grew) {
      grew = false;
      for (final c in controls) {
        if (c.group != 0 && out.contains(c.group) && out.add(c.id)) grew = true;
      }
    }
    return out;
  }

  /// Removes controls (a group goes with what it holds). How many went.
  int remove(Iterable<int> ids) {
    final gone = withChildren(ids);
    final before = controls.length;
    controls.removeWhere((c) => gone.contains(c.id));
    return before - controls.length;
  }

  // ---- pages

  int addPage([String name = '']) {
    final names = [for (final p in pagesOf(controls)) p.name];
    final g =
        Control(
            kind: ControlKind.group,
            name: uniqueName(name.isEmpty ? 'Page' : name, names),
          )
          ..id = nextId++
          ..gw = 12
          ..gh = 1;
    controls.add(g);
    keyAll(controls);
    return g.id;
  }

  int removePage(int page) {
    if (page == 0) return clearPage(0);
    return remove([page]);
  }

  /// Empties a page (page 0: what is on no page); the page stays. How many controls went.
  int clearPage(int page) {
    final ids = [
      for (final c in pageItems(controls, page))
        if (!(c.isGroup && page == 0)) c.id,
    ];
    return remove(ids);
  }

  /// Moves a page one place (-1 before, 1 after) among the pages.
  bool movePage(int page, int delta) {
    final tops = [
      for (final c in controls)
        if (c.isGroup && c.group == 0) c,
    ];
    final i = tops.indexWhere((c) => c.id == page);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= tops.length) return false;
    final a = controls.indexOf(tops[i]), b = controls.indexOf(tops[j]);
    final t = controls[a];
    controls[a] = controls[b];
    controls[b] = t;
    return true;
  }

  void renamePage(int page, String name) {
    final c = byId(page);
    if (c == null || name.trim().isEmpty) return;
    c.name = name.trim();
    keyAll(controls);
  }

  // ---- sections: a group inside a page

  int addSection(int page, String name) {
    final g = Control(kind: ControlKind.group, name: name)
      ..group = page
      ..gw = 12
      ..gh = 1;
    return add(g, page: page);
  }

  // ---- views

  List<String> get viewNames => [for (final v in views) v.name];

  String newView([String name = '']) {
    final n = uniqueName(name.trim().isEmpty ? 'View' : name.trim(), viewNames);
    views.add(ViewDoc(n, _snapshot()));
    activeView = n;
    viewsRevision++;
    notifyListeners();
    onChanged?.call();
    return n;
  }

  bool recallView(String name) {
    for (final v in views) {
      if (v.name == name) {
        controls = [for (final c in v.controls) c.clone()];
        activeView = name;
        clearHistory();
        viewsRevision++;
        changed();
        return true;
      }
    }
    return false;
  }

  bool deleteView(String name) {
    final n = views.length;
    views.removeWhere((v) => v.name == name);
    if (views.length == n) return false;
    if (activeView == name) activeView = '';
    viewsRevision++;
    notifyListeners();
    onChanged?.call();
    return true;
  }

  bool renameView(String name, String to) {
    final t = to.trim();
    if (t.isEmpty || (t != name && viewNames.contains(t))) return false;
    for (final v in views) {
      if (v.name == name) {
        v.name = t;
        if (activeView == name) activeView = t;
        viewsRevision++;
        notifyListeners();
        onChanged?.call();
        return true;
      }
    }
    return false;
  }

  // ---- replacing everything (a file opened, the start)

  void replace(List<Control> next, List<ViewDoc> nextViews, String active) {
    controls = next;
    views
      ..clear()
      ..addAll(nextViews);
    activeView = viewNames.contains(active) ? active : '';
    var high = 0;
    for (final c in controls) {
      if (c.id > high) high = c.id;
    }
    for (final v in views) {
      for (final c in v.controls) {
        if (c.id > high) high = c.id;
      }
    }
    if (high >= nextId) nextId = high + 1;
    clearHistory();
    viewsRevision++;
    changed();
  }

  // ---- copies

  /// Copies of these controls (a group with what it holds), with new ids; kept in their places, or moved by ([dx], [dy]).
  List<Control> copies(Iterable<int> ids, {int dx = 0, int dy = 0}) {
    final all = withChildren(ids);
    final map = <int, int>{};
    final out = <Control>[];
    for (final c in controls) {
      if (!all.contains(c.id)) continue;
      final n = c.clone();
      n.id = nextId++;
      map[c.id] = n.id;
      out.add(n);
    }
    for (final n in out) {
      if (n.group != 0 && map.containsKey(n.group)) n.group = map[n.group]!;
      n.gx = (n.gx + dx).clamp(0, Control.gridColumns - (n.gw > 0 ? n.gw : 1));
      n.gy += dy;
    }
    return out;
  }
}
