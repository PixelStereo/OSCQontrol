// What the front page of the web interface (assets/web/shell.html) is told and may ask: the devices and their namespaces,
// putting addresses on the page, the pages, the file, the preferences of new controls. Everything goes through AppState,
// so the free limit and undo hold here as in the application.
import 'dart:convert';

import '../core/control.dart';
import '../core/json.dart';
import '../core/tree.dart';
import '../state/app_state.dart';
import '../state/devices.dart';

/// More controls than this from one node: the operator confirms.
const _confirmAbove = 20;

const _targetsAtOnce = 256, _nodesAtMost = 20000, _pointsAtMost = 2000;

typedef Send = void Function(Map<String, Object?> message);

class WebShell {
  WebShell(this.app);

  final AppState app;

  // ---- what it is told

  Map<String, Object?> devicesMessage() => {
    't': 'devices',
    'list': [
      for (final d in app.devices.devices)
        {
          'id': d.id,
          'name': d.name.isEmpty ? d.where : d.name,
          'address': d.where,
          'online': d.online || d.kind == DeviceKind.osc || d.ready,
          'state': d.state.name,
          'kind': d.kind == DeviceKind.osc ? 'osc' : 'oscquery',
        },
    ],
    'nearby': [
      for (final s in app.devices.nearby.values)
        if (!s.oscQuery)
          {
            'name': s.name,
            'computer': s.host.replaceFirst(RegExp(r'(\.local)?\.?$'), ''),
            'address': s.host,
            'port': s.port,
            'added': app.devices.devices.any(
              (d) =>
                  d.kind == DeviceKind.osc &&
                  d.host == s.host &&
                  d.port == s.port,
            ),
          },
    ],
  };

  /// null: nothing to show yet.
  Map<String, Object?>? treeMessage(Device d) {
    if (d.kind == DeviceKind.query && !d.ready) return null;
    var left = _nodesAtMost;
    Map<String, Object?> node(RemoteNode n, int depth) {
      left--;
      final o = <String, Object?>{'n': n.name, 'p': n.path};
      if (n.type.isNotEmpty) o['t'] = n.type;
      final about = n.description;
      if (about.isNotEmpty) {
        o['d'] = about.length > 200 ? about.substring(0, 200) : about;
      }
      if (n.isParam) {
        final info = n.toParamInfo();
        if (info != null && info.isNumber) o['r'] = [info.min, info.max];
        final widgets = app.widgetsFor(d.id, n.path);
        if (widgets.isNotEmpty) o['w'] = widgets;
      }
      if (n.isContainer && depth < 64) {
        final list = <Object?>[];
        for (final child in n.children.values) {
          if (left <= 0) break;
          list.add(node(child, depth + 1));
        }
        o['c'] = list;
      }
      return o;
    }

    return {'t': 'tree', 'device': d.id, 'root': node(d.tree.root, 0)};
  }

  Map<String, Object?> prefsMessage() => {
    't': 'prefs',
    'prefs': {
      'widgets': app.prefs.widgets,
      'sizes': app.prefs.sizes,
      'inspector': app.prefs.inspectorAlways ? 'always' : 'onDemand',
      'physics': app.prefs.physicsWidget,
      'pages': app.prefs.sharedPages ? 'shared' : 'perScreen',
    },
    'options': {
      'types': Prefs.typeWidgets,
      'sizeWidgets': _sizeWidgets,
      'defaults': {for (final w in _sizeWidgets) w: _sizeOf(w)},
    },
  };

  static final List<String> _sizeWidgets = {
    for (final list in Control.widgetChoices.values) ...list,
  }.toList();

  static List<int> _sizeOf(String widget) {
    final kind = Control.widgetChoices.entries
        .firstWhere((e) => e.value.contains(widget))
        .key;
    final (w, h) = Control.defaultSize(widget, kind);
    return [w, h];
  }

  // ---- what it asks

  int _page(Object? v) {
    final id = v is String ? int.tryParse(v) ?? 0 : 0;
    return app.pages.any((p) => p.id == id) ? id : app.pageId;
  }

  int _device(Object? v) => v is num && v.isFinite ? v.toInt() : 0;

  List<(int, String)> _targets(Object? v) => [
    for (final t in listOf(v).take(_targetsAtOnce))
      if (t is Map && t['path'] is String)
        (_device(t['device']), t['path'] as String),
  ];

  String get _full =>
      'The free version holds ${app.store.widgetLimit} widgets: unlock OSCQontrol in the application';

  /// A request of the front page. [reply] answers it alone, [say] tells every front page. false: not one of these.
  bool handle(
    String type,
    Json o, {
    required Send reply,
    required void Function(String) say,
  }) {
    final devices = app.devices;
    final id = _device(o['device']);
    switch (type) {
      case 'open':
        if (devices.device(id)?.state
            case DeviceState.failed || DeviceState.idle) {
          devices.open(id);
        }
      case 'addDevice':
        final port = _device(o['port']);
        final host = strOf(o['host']).trim();
        var name = strOf(o['name']).trim();
        if (name.length > 60) name = name.substring(0, 60);
        if (port < 1 || port > 65535 || host.isEmpty || host.length > 253) {
          say('Give it as host:port');
        } else if (o['kind'] == 'osc') {
          devices.addOscDevice(name.isEmpty ? host : name, host, port);
          app.keepDevices();
        } else {
          final made = devices.addDevice(
            name.isEmpty ? '$host:$port' : name,
            host,
            port,
          );
          devices.device(made)
            ?..manual = true
            ..online = true;
          devices.open(made);
          app.keepDevices();
        }
      case 'renameDevice':
        final name = strOf(o['name']).trim();
        if (name.isEmpty || name.length > 60) {
          say('This name cannot be used');
        } else {
          devices.rename(id, name);
          app.keepDevices();
        }
      case 'removeDevice':
        if (devices.remove(id)) {
          app.keepDevices();
        } else {
          say('Controls still show this device: delete them first');
        }
      case 'addPoint':
        final path = strOf(o['path']).trim();
        final added =
            (devices.device(id)?.points.length ?? 0) < _pointsAtMost &&
            devices.addPoint(
              id,
              OscPoint(
                path: path,
                type: strOf(o['type'], 'f'),
                min: numOf(o['min'], 0),
                max: numOf(o['max'], 1),
              ),
            );
        if (!added) {
          say(
            'This address cannot be added (a path like /layer/1/opacity, not used yet)',
          );
        } else {
          app.keepDevices();
          if (o['widget'] == true) _add([(id, path)], o, say);
        }
      case 'pointRange':
        if (devices.setPointRange(
          id,
          strOf(o['path']),
          numOf(o['min'], 0),
          numOf(o['max'], 0),
        )) {
          app.keepDevices();
        } else {
          say('The maximum must be above the minimum');
        }
      case 'removePoint':
        final path = strOf(o['path']);
        if (devices.removePoint(id, path, used: _used)) {
          app.keepDevices();
        } else {
          say('A control still uses this address');
        }
      case 'add':
        _add(_targets(o['targets']), o, say);
      case 'addNode':
        _node(
          id,
          strOf(o['path']),
          o['as'] == 'page',
          _page(o['page']),
          o['confirmed'] == true,
          reply,
          say,
        );
      case 'pages':
        _pages(strOf(o['op']), _page(o['page']), strOf(o['name']), say);
      case 'undo':
        say(app.store.canUndo ? 'Undone' : 'Nothing to undo');
        app.undo();
      case 'redo':
        say(app.store.canRedo ? 'Redone' : 'Nothing to redo');
        app.redo();
      case 'setPrefs':
        _setPrefs(mapOf(o['prefs']));
      case 'save':
        reply({
          't': 'file',
          'name': 'Interface.oscqontrol',
          'doc': app.toDocument(),
        });
      case 'load':
        String? why;
        try {
          why = app.loadDocument(mapOf(o['doc']));
        } on Object {
          why = 'Not a OSCQontrol interface';
        }
        say(why ?? 'Interface opened');
      default:
        return false;
    }
    return true;
  }

  bool _used(int scope, String path) {
    final all = [
      app.store.controls,
      for (final v in app.store.views) v.controls,
    ].expand((l) => l);
    return all.any(
      (c) =>
          (c.boundScope == scope && c.boundPaths.contains(path)) ||
          c.targets.any((t) => t.scope == scope && t.path == path),
    );
  }

  /// Addresses put on the page: a macro, an XY pad for two numbers of one device, else a control each.
  void _add(
    List<(int, String)> targets,
    Json o,
    void Function(String) say, {
    (int, int)? at,
  }) {
    if (targets.isEmpty) return;
    if (!app.store.canAdd(1)) {
      app.requestPaywall();
      say(_full);
      return;
    }
    final page = _page(o['page']);
    final widget = strOf(o['widget']);
    final macro = strOf(o['macro']);
    if (const ['slider', 'switch', 'button', 'hold'].contains(macro)) {
      final made = app.addMacro(targets, macro, page: page, at: at);
      say(
        made != 0
            ? 'Added a multi-target interaction for ${targets.length} parameters'
            : 'These cannot be sent to',
      );
      return;
    }
    bool number((int, String) t) {
      final info = app.devices.info(t.$1, t.$2);
      return info != null && info.isNumber && info.canWrite;
    }

    if (o['pad'] == true &&
        widget.isEmpty &&
        targets.length == 2 &&
        targets[0].$1 == targets[1].$1 &&
        targets.every(number)) {
      final made = app.addPad(
        targets[0].$1,
        targets[0].$2,
        targets[1].$2,
        page: page,
        at: at,
      );
      say(made != 0 ? 'Added an XY pad' : 'These cannot make a pad');
      return;
    }
    final added = app.store.oneStep(() {
      var n = 0;
      for (final (scope, path) in targets) {
        if (app.addParam(
              scope,
              path,
              widget: widget,
              page: page,
              at: targets.length == 1 ? at : null,
            ) !=
            0) {
          n++;
        }
      }
      return n;
    });
    say(added != 0 ? 'Added $added control(s)' : 'Not shown as a control');
  }

  void _node(
    int scope,
    String path,
    bool asPage,
    int page,
    bool confirmed,
    Send reply,
    void Function(String) say,
  ) {
    final n = app.countNode(scope, path);
    if (n == 0) {
      say('Nothing to add here');
    } else if (!app.store.canAdd(n)) {
      app.requestPaywall();
      say(_full);
    } else if (n > _confirmAbove && !confirmed) {
      reply({
        't': 'confirm',
        'n': n,
        'device': scope,
        'path': path,
        'as': asPage ? 'page' : 'group',
        'page': '$page',
      });
    } else {
      final added = app.addNode(scope, path, asPage: asPage, page: page);
      say('Added a ${asPage ? 'page' : 'group'} with $added control(s)');
    }
  }

  /// Something dragged from the tree and let go on the controls page: [o] as the page sends it.
  void drop(Json o, {required Send reply, required void Function(String) say}) {
    final Object? data;
    try {
      data = jsonDecode(strOf(o['data']));
    } on FormatException {
      return;
    }
    final list = listOf(data);
    final targets = _targets(list);
    final onto = int.tryParse(strOf(o['onto'])) ?? 0;
    if (onto != 0) {
      final tile = app.store.byId(onto);
      if (tile == null || targets.isEmpty) return;
      if (!tile.macro && o['add'] != true) {
        // a view of one address: it talks to the one dropped on it
        say(app.retarget(onto, targets.first.$1, targets.first.$2));
        return;
      }
      app.store.oneStep(() {
        // Alt: it sends to this one as well, so it becomes a multi-target interaction
        if (!tile.macro && !app.toMulti(onto)) {
          say('This tile cannot send to several addresses');
          return;
        }
        final n = app.addToMacro(onto, targets);
        say(n != 0 ? 'Now sending to $n more' : 'Nothing to add');
      });
      return;
    }
    if (list.length == 1 && mapOf(list.first)['node'] == true) {
      final n = mapOf(list.first);
      _node(
        _device(n['device']),
        strOf(n['path']),
        n['as'] == 'page',
        _page(o['page']),
        false,
        reply,
        say,
      );
      return;
    }
    final y = _device(o['y']);
    _add(
      targets,
      {'page': o['page'], 'pad': true},
      say,
      at: y < 9999 && o['y'] is num ? (_device(o['x']), y) : null,
    );
  }

  void _pages(String op, int page, String name, void Function(String) say) {
    switch (op) {
      case 'add':
        app.addPage(name.length > 60 ? name.substring(0, 60) : name);
        say('Page added');
      case 'remove':
        if (page == 0) return say('No page to remove');
        app.removePage(page);
        say('Page removed');
      case 'clear':
        app.clearPage(page);
        say('Page cleared');
      case 'clearAll':
        app.store.checkpoint();
        app.store.controls.clear();
        app.store.changed();
        say('All controls removed');
      case 'new':
        app.newInterface();
        say('A new, empty interface');
    }
  }

  /// The preferences of new controls and of the page, and nothing else: what protects this page (its code, whether it is
  /// served at all) is changed in the application only.
  void _setPrefs(Json o) {
    final p = Prefs.fromJson(app.prefs.toJson());
    if (o['widgets'] is Map) {
      final w = mapOf(o['widgets']);
      p.widgets = Prefs().widgets;
      for (final e in Prefs.typeWidgets.entries) {
        final v = strOf(w[e.key]);
        if (e.value.contains(v)) p.widgets[e.key] = v;
      }
    }
    if (o['sizes'] is Map) {
      final sizes = mapOf(o['sizes']);
      p.sizes = {};
      for (final w in _sizeWidgets) {
        final a = listOf(sizes[w]);
        if (a.length == 2) {
          p.sizes[w] = [
            clampI(intOf(a[0], 1), 1, 12),
            clampI(intOf(a[1], 1), 1, 40),
          ];
        }
      }
    }
    if (o['inspector'] is String) {
      p.inspectorAlways = o['inspector'] != 'onDemand';
    }
    if (Prefs.typeWidgets['float']!.contains(o['physics'])) {
      p.physicsWidget = o['physics'] as String;
    }
    if (o['pages'] is String) p.sharedPages = o['pages'] != 'perScreen';
    app.setPrefs(p);
    app.store.touch(); // the controls pages are told again
  }
}
