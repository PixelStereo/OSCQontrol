// The explorer: the devices of the network and their namespaces. A parameter is tapped to be put on the page (with the
// widget of your choice), added with its + button, dragged onto the page, or several are selected and made one control
// (an XY pad, or a macro that sends to all of them). With a mouse: a click selects (Cmd/Ctrl, Shift for several), a double
// click adds, the right button has the menu of what can be made.
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../core/control.dart';
import '../core/tree.dart';
import '../state/app_state.dart';
import '../state/devices.dart';
import 'desktop.dart';
import 'dialogs.dart';
import 'scope.dart';
import 'controls/sliders.dart';
import 'theme.dart';
import 'tile.dart';

/// What is dragged from the explorer to the page.
class DropPayload {
  const DropPayload(
    this.scope,
    this.path, {
    this.node = false,
    this.others = const [],
  });

  final int scope;
  final String path;
  final bool node; // a whole node of the namespace
  final List<(int, String)> others; // the rest of the selection, dragged along
}

class Explorer extends StatefulWidget {
  const Explorer({
    super.key,
    this.onDone,
    this.onPick,
    this.draggable = false,
    this.dense = false,
  });

  /// Called after something was put on the page (a phone closes the explorer).
  final VoidCallback? onDone;

  /// Pick mode: tapping a parameter gives it to the caller instead of putting it on the page.
  final void Function(int scope, String path)? onPick;
  final bool draggable;
  final bool dense;

  @override
  State<Explorer> createState() => _ExplorerState();
}

class _Entry {
  _Entry(this.scope, this.node, this.depth);
  final int scope;
  final RemoteNode node;
  final int depth;
}

class _ExplorerState extends State<Explorer> {
  final _find = TextEditingController();
  final Map<String, (int, String)> _picked = {};
  bool _selecting = false;
  int _added = 0; // what was put on the page since the explorer opened (the page is under it on a phone)
  String _lastAdded = '';
  final List<(int, String)> _visible =
      []; // the parameters shown, in order: what a Shift-click spans
  (int, String)? _anchor;
  String _clicked = '';
  DateTime _clickedAt = DateTime(0);

  AppState get app => AppScope.of(context);

  // Where the list was left: the explorer is closed and opened again, it comes back to the same place.
  ScrollController? _scrollC;
  ScrollController get _scroll =>
      _scrollC ??= ScrollController(initialScrollOffset: app.explorerScroll);

  @override
  void dispose() {
    _scrollC?.dispose();
    _find.dispose();
    super.dispose();
  }

  String _key(int scope, String path) => '$scope:$path';

  bool _controllable(RemoteNode n) {
    return n.toParamInfo() != null;
  }

  /// A row a parameter or an action is: it is put on the page, and a folder unfolds.
  bool _isLeaf(RemoteNode n) =>
      n.type.isNotEmpty || (!n.isContainer && n.toParamInfo() != null);

  /// Two numbers sent in one message (position: ff): one XY pad, not two controls.
  bool _isPad(RemoteNode n) =>
      n.isMulti &&
      n.tags.length == 2 &&
      n.tags.every((t) => t == 'f' || t == 'i');

  // ---- what is shown

  List<_Entry> _entries(Device d, String filter) {
    final out = <_Entry>[];
    final f = filter.toLowerCase();
    bool matches(RemoteNode n) =>
        n.path.toLowerCase().contains(f) ||
        n.description.toLowerCase().contains(f);
    bool any(RemoteNode n) => matches(n) || n.children.values.any(any);
    void walk(RemoteNode n, int depth) {
      for (final c in n.children.values) {
        // the two values of a pad are its own row: their #1 and #2 are not shown again
        if (_isPad(n) && c.arg > 0) continue;
        if (f.isNotEmpty && !any(c)) continue;
        out.add(_Entry(d.id, c, depth));
        final open =
            f.isNotEmpty || app.explorerOpen.contains(_key(d.id, c.path));
        if (c.isContainer && open) walk(c, depth + 1);
      }
    }

    walk(d.tree.root, 0);
    return out;
  }

  // ---- actions

  Future<void> _tapLeaf(Device d, RemoteNode n) async {
    if (widget.onPick != null) {
      widget.onPick!(d.id, n.path);
      return;
    }
    if (_isPad(n) && !_selecting) {
      _quickAdd(d, n);
      return;
    }
    if (_selecting) {
      setState(() {
        final k = _key(d.id, n.path);
        if (_picked.remove(k) == null && _controllable(n)) {
          _picked[k] = (d.id, n.path);
        }
      });
      return;
    }
    if (isComputer) {
      _click(d, n);
      return;
    }
    final widgets = app.widgetsFor(d.id, n.path);
    if (widgets.isEmpty) {
      app.say('Nothing on the page can show this one');
      return;
    }
    final i = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) =>
          _AddSheet(app: app, scope: d.id, node: n, widgets: widgets),
    );
    if (i == null) return;
    final id = app.addParam(d.id, n.path, widget: i >= 0 ? widgets[i] : '');
    if (id != 0) {
      K.bump();
      _noted(n.name);
    }
  }

  void _click(Device d, RemoteNode n) {
    final k = _key(d.id, n.path), here = (d.id, n.path), now = DateTime.now();
    final twice =
        k == _clicked && now.difference(_clickedAt) < kDoubleTapTimeout;
    _clicked = k;
    _clickedAt = now;
    if (twice && !commandHeld && !shiftHeld) {
      _clicked = '';
      _quickAdd(d, n);
      return;
    }
    if (!_controllable(n)) return;
    setState(() {
      final from = _anchor == null ? -1 : _visible.indexOf(_anchor!);
      final to = _visible.indexOf(here);
      if (shiftHeld && from >= 0 && to >= 0) {
        _picked.clear();
        for (final e in _visible.sublist(
          from < to ? from : to,
          (from < to ? to : from) + 1,
        )) {
          _picked[_key(e.$1, e.$2)] = e;
        }
        return;
      }
      if (commandHeld) {
        if (_picked.remove(k) == null) _picked[k] = here;
      } else {
        _picked
          ..clear()
          ..[k] = here;
      }
      _anchor = here;
    });
  }

  /// The right button on a parameter or a node: all that can be made of it, or of the selection it is part of.
  Future<void> _menu(Device d, RemoteNode n, Offset at) async {
    final param = _isLeaf(n) && _controllable(n);
    if (param && !_picked.containsKey(_key(d.id, n.path))) {
      setState(() {
        _picked
          ..clear()
          ..[_key(d.id, n.path)] = (d.id, n.path);
      });
    }
    final entries = <PopupMenuEntry<VoidCallback>>[];
    void item(String label, VoidCallback run) =>
        entries.add(PopupMenuItem(value: run, height: 34, child: Text(label)));
    void head(String label) => entries.add(
      PopupMenuItem(
        enabled: false,
        height: 28,
        child: Text(label, style: K.caption(size: 11)),
      ),
    );
    void node() {
      void add(bool asPage) {
        final added = app.addNode(d.id, n.path, asPage: asPage);
        if (added != 0) app.say('Added $added controls');
      }

      item('As a section of the page', () => add(false));
      item('As a new page', () => add(true));
    }

    if (!param) {
      head('ADD ALL ITS PARAMETERS');
      node();
    } else if (_picked.length == 1 && _isPad(n)) {
      item('Add as an XY pad', () => _quickAdd(d, n));
    } else if (_picked.length == 1) {
      item('Add to the page', () => _quickAdd(d, n));
      head('ADD AS');
      for (final w in app.widgetsFor(d.id, n.path)) {
        item(Control.widgetNames[w] ?? w, () {
          if (app.addParam(d.id, n.path, widget: w) != 0) _noted(n.name);
        });
      }
      if (n.isContainer) {
        head('EACH OF ITS VALUES');
        node();
      }
    } else {
      if (_canPad) item('Add as an XY pad', _addPad);
      if (_canBalls) item('Add as a pad of balls', _addBalls);
      item('Add ${_picked.length} controls', _addSelected);
      head('ONE CONTROL THAT SENDS TO ALL OF THEM');
      for (final (kind, label) in const [
        ('slider', 'A fader (each in its own range)'),
        ('switch', 'A switch'),
        ('button', 'A scene button (once, when pressed)'),
        ('hold', 'A hold button (high while held)'),
      ]) {
        item(label, () => _macro(kind));
      }
    }
    final screen = MediaQuery.sizeOf(context);
    final run = await showMenu<VoidCallback>(
      context: context,
      color: K.panel2,
      position: RelativeRect.fromLTRB(
        at.dx,
        at.dy,
        screen.width - at.dx,
        screen.height - at.dy,
      ),
      items: entries,
    );
    if (run != null && mounted) run();
  }

  void _noted(String name) {
    if (widget.onDone == null) {
      app.say('Added $name');
      return;
    }
    setState(() {
      _added++;
      _lastAdded = name;
    });
  }

  void _quickAdd(Device d, RemoteNode n) {
    if (n.isContainer && !_controllable(n)) {
      _addNode(d, n);
      return;
    }
    if (_isPad(n)) {
      final id = app.addPad(d.id, '${n.path}#1', '${n.path}#2');
      if (id != 0) {
        K.bump();
        _noted(n.name);
      } else {
        app.say('Nothing on the page can show this one');
      }
      return;
    }
    final id = app.addParam(d.id, n.path);
    if (id != 0) {
      K.bump();
      _noted(n.name);
    } else {
      app.say('Nothing on the page can show this one');
    }
  }

  Future<void> _addNode(Device d, RemoteNode n) async {
    final count = app.countNode(d.id, n.path);
    if (count == 0) {
      app.say('Nothing to add in ${n.name}');
      return;
    }
    if (!app.room(count)) return;
    final c = await choose(
      context,
      '${n.name.isEmpty ? d.name : n.name}: $count controls',
      [
        ('In a section of this page', 'A title, then the controls'),
        ('In a page of their own', 'A new page named after it'),
      ],
    );
    if (c == null) return;
    final added = app.addNode(d.id, n.path, asPage: c == 1);
    if (added == 0) return; // no room: the paywall is open
    app.say('Added $added controls');
    widget.onDone?.call();
  }

  List<(int, String)> get _targets => _picked.values.toList();

  bool get _canPad {
    final t = _targets;
    if (t.length != 2 || t[0].$1 != t[1].$1) return false;
    return t.every((e) => app.devices.info(e.$1, e.$2)?.isNumber ?? false);
  }

  Future<void> _addSelected() async {
    if (!app.room(_targets.length)) return; // all or nothing: the paywall opens
    var n = 0;
    for (final (scope, path) in _targets) {
      if (app.addParam(scope, path) != 0) n++;
    }
    _finishSelect('Added $n controls');
  }

  void _addPad() {
    final t = _targets;
    final id = app.addPad(t[0].$1, t[0].$2, t[1].$2);
    _finishSelect(id != 0 ? 'Added an XY pad' : 'Not possible');
  }

  bool get _canBalls {
    final t = _targets;
    if (t.length < 4 || t.length.isOdd || t.any((e) => e.$1 != t.first.$1)) {
      return false;
    }
    return t.every((e) => app.devices.info(e.$1, e.$2)?.isNumber ?? false);
  }

  void _addBalls() {
    final t = _targets;
    final id = app.addBalls(t.first.$1, [for (final e in t) e.$2]);
    _finishSelect(
      id != 0 ? 'Added a pad of ${t.length ~/ 2} balls' : 'Not possible',
    );
  }

  Future<void> _addMacro() async {
    final i = await choose(
      context,
      'One control for ${_targets.length} parameters',
      [
        (
          'Fader',
          'Its position goes to every parameter, each in its own range',
        ),
        ('Switch', 'On and off for all of them'),
        ('Scene button', 'Sends the high values once when pressed'),
        ('Hold button', 'High values while held, low ones when let go'),
      ],
    );
    if (i == null) return;
    _macro(const ['slider', 'switch', 'button', 'hold'][i]);
  }

  void _macro(String kind) {
    final id = app.addMacro(_targets, kind);
    _finishSelect(
      id != 0 ? 'Added a multi-target control' : 'Nothing there can be set',
    );
  }

  void _finishSelect(String text) {
    setState(() {
      _picked.clear();
      _selecting = false;
    });
    app.say(text);
    widget.onDone?.call();
  }

  // ---- drawing

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: app.devices,
      builder: (context, _) {
        final devices = app.devices.devices;
        if (!app.explorerAutoOpened &&
            devices.length == 1 &&
            devices.first.ready) {
          app.explorerAutoOpened = true;
          app.explorerDevicesOpen.add(devices.first.id);
        }
        final f = _find.text.trim();
        _visible.clear();
        final rows = <Widget>[];
        for (final d in devices) {
          rows.add(_deviceRow(d));
          if (!app.explorerDevicesOpen.contains(d.id) && f.isEmpty) continue;
          if (d.kind == DeviceKind.osc) rows.add(_addPointRow(d));
          if (d.ready || d.kind == DeviceKind.osc) {
            final entries = _entries(d, f);
            if (entries.isEmpty && d.kind == DeviceKind.query && f.isEmpty) {
              rows.add(_note('Nothing in its namespace.'));
            }
            for (final e in entries) {
              if (_isLeaf(e.node) && _controllable(e.node)) {
                _visible.add((d.id, e.node.path));
              }
              rows.add(_nodeRow(d, e));
            }
          } else if (d.state == DeviceState.failed) {
            rows.add(_note(d.failure.isEmpty ? 'Cannot reach it.' : d.failure));
          } else {
            rows.add(_note('Connecting…'));
          }
        }
        final nearby = app.devices.nearby.values
            .where(
              (s) => !devices.any(
                (d) =>
                    d.kind == DeviceKind.osc &&
                    d.host == s.host &&
                    d.port == s.port,
              ),
            )
            .toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.onPick != null ? 'Pick a parameter' : 'Devices',
                        style: K.label(size: 22),
                      ),
                    ),
                  ),
                  if (widget.onPick == null)
                    KButton(
                      icon: _selecting
                          ? Icons.check_circle_rounded
                          : Icons.checklist_rounded,
                      on: _selecting,
                      size: 38,
                      tooltip: 'Select several',
                      onTap: () => setState(() {
                        _selecting = !_selecting;
                        _picked.clear();
                      }),
                    ),
                  if (widget.onPick == null) const SizedBox(width: 6),
                  KButton(
                    icon: Icons.unfold_less_rounded,
                    size: 38,
                    tooltip: 'Collapse all',
                    onTap: () {
                      setState(() {
                        app.explorerOpen.clear();
                        app.explorerDevicesOpen.clear();
                        app.explorerAutoOpened = true;
                        app.explorerScroll = 0;
                      });
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                    },
                  ),
                  const SizedBox(width: 6),
                  KButton(
                    icon: Icons.refresh_rounded,
                    size: 38,
                    tooltip: 'Search the network again',
                    onTap: () => app.devices.rescan(),
                  ),
                  const SizedBox(width: 6),
                  KButton(
                    icon: Icons.add_rounded,
                    label: 'Device',
                    size: 38,
                    onTap: () => showAddDevice(context, app),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                controller: _find,
                onChanged: (_) => setState(() {}),
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Filter the addresses',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: K.dim,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (f.isNotEmpty)
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: K.dim,
                          ),
                          onPressed: () => setState(_find.clear),
                        ),
                      // a working widget on each row, as the OSCQuery view of pxs-qt has it
                      if (widget.onPick == null)
                        IconButton(
                          tooltip: 'Show a widget on each parameter',
                          icon: Icon(
                            Icons.widgets_outlined,
                            size: 20,
                            color: app.prefs.explorerWidgets ? K.acc : K.dim,
                          ),
                          onPressed: () => setState(() {
                            app.prefs.explorerWidgets =
                                !app.prefs.explorerWidgets;
                            app.setPrefs(app.prefs);
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: rows.isEmpty && nearby.isEmpty
                  ? _empty()
                  : NotificationListener<ScrollUpdateNotification>(
                      onNotification: (n) {
                        if (n.depth == 0) app.explorerScroll = n.metrics.pixels;
                        return false;
                      },
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.only(bottom: 90),
                        children: [
                          ...rows,
                          if (nearby.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                              child: Text(
                                'OSC ON THE NETWORK',
                                style: K.caption(size: 11),
                              ),
                            ),
                            for (final s in nearby)
                              ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.sensors_rounded,
                                  color: K.dim,
                                ),
                                title: Text(s.name),
                                subtitle: Text('${s.host}:${s.port}'),
                                // KButton fills the width it is given, so the
                                // trailing slot must be sized or it takes the row.
                                trailing: SizedBox(
                                  width: 34,
                                  child: KButton(
                                    icon: Icons.add_rounded,
                                    size: 34,
                                    onTap: () {
                                      final id = app.devices.addOscDevice(
                                        s.name,
                                        s.host,
                                        s.port,
                                      );
                                      setState(
                                        () => app.explorerDevicesOpen.add(id),
                                      );
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
            ),
            if (_selecting || _picked.length > 1)
              _selectionBar()
            else if (_added > 0 && widget.onDone != null)
              _addedBar(),
          ],
        );
      },
    );
  }

  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_find_rounded, size: 44, color: K.dim),
          const SizedBox(height: 14),
          Text('Looking for devices…', style: K.label(size: 18)),
          const SizedBox(height: 8),
          Text(
            'OSCQuery devices of your network appear here by themselves. Allow OSCQontrol to use the local network when iOS asks. You can also add one by its address.',
            textAlign: TextAlign.center,
            style: K.label(size: 14, color: K.dim, weight: FontWeight.w400),
          ),
          const SizedBox(height: 16),
          KButton(
            icon: Icons.add_rounded,
            label: 'Add a device',
            size: 42,
            onTap: () => showAddDevice(context, app),
          ),
        ],
      ),
    ),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(44, 4, 16, 8),
    child: Text(
      text,
      style: K.label(size: 13, color: K.dim, weight: FontWeight.w400),
    ),
  );

  Color _stateColor(DeviceState s) => switch (s) {
    DeviceState.ready => K.ok,
    DeviceState.connecting => K.warn,
    DeviceState.failed => K.bad,
    DeviceState.idle => K.dim2,
  };

  Widget _deviceRow(Device d) {
    final open =
        app.explorerDevicesOpen.contains(d.id) || _find.text.isNotEmpty;
    return InkWell(
      onTap: () {
        setState(
          () => open
              ? app.explorerDevicesOpen.remove(d.id)
              : app.explorerDevicesOpen.add(d.id),
        );
        if (d.kind == DeviceKind.query &&
            (d.state == DeviceState.failed || d.state == DeviceState.idle)) {
          app.devices.open(d.id);
        }
      },
      child: Container(
        height: 54,
        padding: const EdgeInsets.only(left: 14, right: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: K.line, width: 0.5)),
        ),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _stateColor(d.state),
                boxShadow: d.ready ? K.glow(K.ok, blur: 6, alpha: 0.6) : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: K.label(size: 16),
                  ),
                  Text(
                    '${d.kind == DeviceKind.osc ? 'OSC · ' : ''}${d.where}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: K.caption(size: 11.5),
                  ),
                ],
              ),
            ),
            Icon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: K.dim,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz_rounded, color: K.dim),
              color: K.panel2,
              onSelected: (v) => _deviceMenu(d, v),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
                if (d.kind == DeviceKind.query)
                  const PopupMenuItem(
                    value: 'reconnect',
                    child: Text('Reconnect'),
                  ),
                if (d.kind == DeviceKind.osc)
                  const PopupMenuItem(
                    value: 'point',
                    child: Text('Add an address'),
                  ),
                const PopupMenuItem(value: 'remove', child: Text('Remove')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deviceMenu(Device d, String v) async {
    switch (v) {
      case 'rename':
        final n = await promptText(context, 'Rename', initial: d.name);
        if (n != null && n.isNotEmpty) app.devices.rename(d.id, n);
      case 'reconnect':
        app.devices.open(d.id);
      case 'point':
        await showAddPoint(context, app, d);
      case 'remove':
        if (!app.devices.remove(d.id)) {
          app.say(
            'A control still shows ${d.name}: remove it from the page first',
          );
        }
    }
  }

  Widget _addPointRow(Device d) => InkWell(
    onTap: () => showAddPoint(context, app, d),
    child: Container(
      height: 44,
      padding: const EdgeInsets.only(left: 40),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          const Icon(Icons.add_rounded, size: 18, color: K.acc),
          const SizedBox(width: 8),
          Text('Address…', style: K.label(size: 14, color: K.acc)),
        ],
      ),
    ),
  );

  Widget _nodeRow(Device d, _Entry e) {
    final n = e.node;
    // A node with a type is a parameter, even when it has children too (a value and its enable switch, a color and
    // its r, g, b): it is tapped to be put on the page, and unfolded by its arrow.
    final leaf = _isLeaf(n);
    final folder = n.isContainer;
    final ok = leaf ? _controllable(n) : true;
    final key = _key(d.id, n.path);
    final open = _find.text.isNotEmpty || app.explorerOpen.contains(key);
    final picked = _picked.containsKey(key);
    final tag = leaf ? _tagName(n) : '';
    void toggle() => setState(
      () => open ? app.explorerOpen.remove(key) : app.explorerOpen.add(key),
    );
    final inline =
        leaf && ok && app.prefs.explorerWidgets && widget.onPick == null;
    Widget row = InkWell(
      onTap: leaf && ok ? () => _tapLeaf(d, n) : (folder ? toggle : null),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: widget.dense ? 40 : 46,
            padding: EdgeInsets.only(left: 14.0 + e.depth * 16, right: 6),
            color: picked ? K.acc.withValues(alpha: 0.14) : null,
            child: Row(
              children: [
                if (_selecting && leaf)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      picked
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 22,
                      color: picked ? K.acc : (ok ? K.dim : K.dim2),
                    ),
                  )
                else
                  SizedBox(
                    width: 22,
                    child: folder
                        ? InkResponse(
                            onTap: toggle,
                            child: Icon(
                              open
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded,
                              size: 20,
                              color: K.dim,
                            ),
                          )
                        : null,
                  ),
                Expanded(
                  child: Text(
                    n.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: K.label(
                      size: 15,
                      color: ok ? (leaf ? K.text : K.text) : K.dim2,
                      weight: leaf ? FontWeight.w400 : FontWeight.w600,
                    ),
                  ),
                ),
                if (tag.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(_tagName(n), style: K.mono),
                  ),
                if (!_selecting && (ok || folder) && widget.onPick == null)
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        leaf && ok
                            ? Icons.add_circle_outline_rounded
                            : Icons.library_add_outlined,
                        size: 22,
                        color: K.acc,
                      ),
                      tooltip: leaf && ok ? 'Add to the page' : 'Add all of it',
                      onPressed: () => _quickAdd(d, n),
                    ),
                  ),
              ],
            ),
          ),
          if (inline)
            Padding(
              // under the name, indented like it
              padding: EdgeInsets.only(
                left: 14.0 + e.depth * 16 + 22,
                right: 12,
                bottom: 6,
              ),
              child: SizedBox(height: 34, child: _inline(d, n, wide: true)),
            ),
        ],
      ),
    );
    if (isComputer && widget.onPick == null && !_selecting && ok) {
      final child = row;
      row = GestureDetector(
        onSecondaryTapUp: (t) => _menu(d, n, t.globalPosition),
        child: child,
      );
    }
    if (widget.draggable && !_selecting && ok && widget.onPick == null) {
      final data = DropPayload(
        d.id,
        n.path,
        node: !(leaf && ok),
        others: picked
            ? [
                for (final e in _picked.entries)
                  if (e.key != key) e.value,
              ]
            : const [],
      );
      final feedback = Material(
        type: MaterialType.transparency,
        child: Transform.translate(
          offset: const Offset(-60, -24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: K.acc,
              borderRadius: BorderRadius.circular(12),
              boxShadow: K.glow(K.acc, blur: 16),
            ),
            child: Text(
              data.others.isEmpty
                  ? n.name
                  : '${data.others.length + 1} addresses',
              style: K.label(size: 15, color: K.onAcc),
            ),
          ),
        ),
      );
      // a mouse drags at once; a finger holds first, so that the list still scrolls
      row = isComputer
          ? Draggable<DropPayload>(
              data: data,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: feedback,
              child: row,
            )
          : LongPressDraggable<DropPayload>(
              data: data,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: feedback,
              onDragStarted: K.bump,
              child: row,
            );
    }
    return row;
  }

  /// The widget a parameter has on the page, working in its row: it sets and shows the value like the page does.
  Widget _inline(Device d, RemoteNode n, {bool wide = false}) {
    final c = app.inlineControl(d.id, n.path);
    if (c == null) return const SizedBox.shrink();
    return SizedBox(
      width: wide ? double.infinity : 170,
      height: 34,
      child: _Inline(app: app, control: c),
    );
  }

  String _tagName(RemoteNode n) {
    final i = n.toParamInfo();
    if (i == null) return n.type;
    return switch (i.type) {
      ParamType.float => i.signal ? 'f · signal' : 'f',
      ParamType.int => i.signal ? 'i · signal' : 'i',
      ParamType.bool => i.signal ? 'T · signal' : 'T',
      ParamType.choice => 'menu',
      ParamType.text => n.isMulti ? n.type : 's',
      ParamType.trigger => i.signal ? 'N · signal' : 'N',
    };
  }

  Widget _addedBar() {
    return Frosted(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: K.ok, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _added == 1
                      ? 'Added $_lastAdded'
                      : '$_added added, the last: $_lastAdded',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: K.label(size: 15),
                ),
              ),
              KButton(label: 'Done', on: true, size: 40, onTap: widget.onDone),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionBar() {
    final n = _picked.length;
    return Frosted(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 110),
                child: Text(
                  n == 0 ? 'Select parameters' : '$n selected',
                  style: K.label(size: 15),
                ),
              ),
              if (n >= 2)
                KButton(label: 'One control', size: 38, onTap: _addMacro),
              if (_canPad) KButton(label: 'XY pad', size: 38, onTap: _addPad),
              if (_canBalls)
                KButton(label: 'Balls', size: 38, onTap: _addBalls),
              KButton(
                label: n == 0 ? 'Add' : 'Add $n',
                on: n > 0,
                size: 38,
                onTap: n == 0 ? null : _addSelected,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The widget of a row, heard by the engine while the row is there.
class _Inline extends StatefulWidget {
  const _Inline({required this.app, required this.control});

  final AppState app;
  final Control control;

  @override
  State<_Inline> createState() => _InlineState();
}

class _InlineState extends State<_Inline> {
  /// The control the engine was told of: a rebuild makes a new one of the same parameter.
  late Control _heard = widget.control;

  @override
  void initState() {
    super.initState();
    widget.app.engine.show(_heard);
  }

  @override
  void didUpdateWidget(_Inline old) {
    super.didUpdateWidget(old);
    final c = widget.control;
    if (c.id == _heard.id && c.boundParam == _heard.boundParam) return;
    widget.app.engine.hide(_heard);
    widget.app.engine.show(_heard = c);
  }

  @override
  void dispose() {
    widget.app.engine.hide(_heard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final c = widget.control;
    return ListenableBuilder(
      listenable: app.engine.notifierOf(c.id),
      builder: (context, _) => controlBody(
        ControlBodyArgs(
          c,
          app.engine,
          accentOf(c),
          app.engine.numbers(c),
          haptics: app.prefs.haptics,
          narrow: true,
        ),
      ),
    );
  }
}

class _AddSheet extends StatelessWidget {
  const _AddSheet({
    required this.app,
    required this.scope,
    required this.node,
    required this.widgets,
  });

  final AppState app;
  final int scope;
  final RemoteNode node;
  final List<String> widgets;

  @override
  Widget build(BuildContext context) {
    final info = node.toParamInfo();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(node.name, style: K.label(size: 20)),
            const SizedBox(height: 2),
            Text(node.path, style: K.mono),
            if (node.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  node.description,
                  style: K.label(
                    size: 13.5,
                    color: K.dim,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
            if (info != null && info.isNumber)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${info.min} to ${info.max}${info.unit.isEmpty ? '' : ' ${info.unit}'}',
                  style: K.caption(size: 12),
                ),
              ),
            const SizedBox(height: 14),
            Text('PUT ON THE PAGE AS', style: K.caption(size: 11)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < widgets.length; i++)
                  KButton(
                    label: Control.widgetNames[widgets[i]] ?? widgets[i],
                    size: 44,
                    on: i == 0,
                    onTap: () => Navigator.pop(context, i),
                  ),
              ],
            ),
            if (app.devices.device(scope)?.kind == DeviceKind.osc) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () {
                  final ok = app.devices.removePoint(
                    scope,
                    node.path,
                    used: (id, path) => app.store.controls.any(
                      (c) =>
                          (c.boundScope == id && c.boundPaths.contains(path)) ||
                          c.targets.any((t) => t.scope == id && t.path == path),
                    ),
                  );
                  Navigator.pop(context);
                  app.say(
                    ok
                        ? 'Address removed'
                        : 'A control still uses this address',
                  );
                },
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: K.bad,
                  size: 20,
                ),
                label: const Text(
                  'Remove this address',
                  style: TextStyle(color: K.bad),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
