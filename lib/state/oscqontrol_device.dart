// OSCQontrol as an OSCQuery device itself, like every Pixel Stereo application: other software (Companion, QLab, a script,
// another OSCQontrol) finds it on the network and drives it.
//   /oscqontrol/page                  the page shown (1, 2, 3...), read and written
//   /oscqontrol/pages/next, prev      the page after, the page before
//   /oscqontrol/pages/<name>          show that page (one per page)
//   /oscqontrol/view                  the view shown (its name), read and written
//   /oscqontrol/views/next, prev      the view after, the view before
//   /oscqontrol/views/<name>          show that view (one per view)
//   /oscqontrol/controls/<page>/<key> the value of a widget: a slider (f), a switch (T), a choice (s), a button (an action), an XY pad (ff).
//                                 Written, it goes to the device the widget shows; read, it is what the widget shows
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pxs_flutter/pxs_flutter.dart'
    show PxsFoundService, PxsOscQueryService, PxsTree;

import '../core/control.dart';
import '../core/layout.dart';
import 'app_state.dart';

/// OSCQontrol's own device: a pxs-core tree (the nodes, what a client is told of them, how OSC is applied to them) served by pxs-flutter (the
/// sockets and Bonjour). Every value is read from the app when asked: nothing is kept here.
class OSCQontrolDevice {
  OSCQontrolDevice(this.app) : name = _deviceName(), tree = PxsTree() {
    service = PxsOscQueryService(tree, name: name);
  }

  final AppState app;
  final String name;
  final PxsTree tree;
  late final PxsOscQueryService service;
  String _signature = '';
  Timer? _rebuild;
  final Map<int, VoidCallback> _watching = {};
  final Map<String, int> _paths = {}; // node path -> control id
  bool _started = false;
  Future<void>? _starting; // a start under way: a second one waits for it instead of racing it for the ports

  static String _deviceName() {
    var h = '';
    try {
      h = Platform.localHostname.replaceAll(RegExp(r'\.local\.?$'), '');
    } on Object {
      h = '';
    }
    return h.isEmpty || h == 'localhost' ? 'OSCQontrol' : 'OSCQontrol ($h)';
  }

  bool get running => _started;
  int get httpPort => service.httpPort;
  int get oscPort => service.oscPort;

  /// Is this service of the network OSCQontrol itself?
  bool isSelf(PxsFoundService s) => s.oscQuery
      ? (s.name == (service.announcedName ?? name) ||
            (s.port == httpPort && httpPort != 0))
      : (s.port == oscPort && oscPort != 0);

  Future<void> start() {
    if (_started) return Future.value();
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    try {
      try {
        await service.start(httpPort: 47802, oscPort: 47801);
      } on Object {
        await service.stop();
        await service.start();
      }
      _started = true;
      app.selfName = name;
      app.selfHttp = service.httpPort;
      app.selfOsc = service.oscPort;
      app.selfAnnounceError = service.advertiseError ?? '';
      app.setPrefs(app.prefs);
      app.addListener(_changed);
      app.store.addListener(_changed);
      _build();
    } on Object catch (e) {
      debugPrint('OSCQontrol device: not started ($e)');
      await service.stop();
    }
  }

  Future<void> stop() async {
    await _starting;
    if (!_started) return;
    _started = false;
    _signature =
        ''; // the nodes are removed below: the next start builds them again
    app.removeListener(_changed);
    app.store.removeListener(_changed);
    _rebuild?.cancel();
    for (final e in _watching.entries) {
      app.engine.notifierOf(e.key).removeListener(e.value);
    }
    _watching.clear();
    await service.stop();
    tree.remove('/oscqontrol');
    app.selfHttp = app.selfOsc = 0;
    app.selfAnnounceError = '';
    app.setPrefs(app.prefs);
  }

  void _changed() {
    _rebuild?.cancel();
    _rebuild = Timer(const Duration(milliseconds: 120), _build);
  }

  // ---- the nodes

  String _sig() {
    final b = StringBuffer();
    for (final p in app.pages) {
      b.write('p${p.id}:${p.name};');
    }
    for (final v in app.store.viewNames) {
      b.write('v$v;');
    }
    b.write('cur${app.store.activeView};');
    for (final c in app.store.controls) {
      if (_exposed(c)) {
        b.write(
          '${c.id}:${c.group}:${c.key}:${c.kind.name}:${c.choices.join(',')}:${c.min}:${c.max}:${c.def}:${c.readOnly || c.signal}:${c.name};',
        );
      }
    }
    return b.toString();
  }

  static bool _exposed(Control c) =>
      const {
        ControlKind.slider,
        ControlKind.toggle,
        ControlKind.choice,
        ControlKind.button,
        ControlKind.pad,
        ControlKind.text,
      }.contains(c.kind) &&
      !(c.kind == ControlKind.button && c.signal); // a lamp is not pressed

  void _build() {
    if (!_started) return;
    final sig = _sig();
    if (sig == _signature) {
      _pump();
      return;
    }
    _signature = sig;
    for (final e in _watching.entries) {
      app.engine.notifierOf(e.key).removeListener(e.value);
    }
    _watching.clear();
    _paths.clear();
    tree.remove('/oscqontrol');
    final pages = app.pages;
    tree.addNode(
      '/oscqontrol/page',
      'i',
      description: 'The page shown',
      min: [1],
      max: [pages.isEmpty ? 1 : pages.length.toDouble()],
      defaults: [1],
      get: () => [_pageIndex(app.pages)],
      set: (v) {
        final i = v.isNotEmpty && v[0] is num ? (v[0] as num).round() : 0;
        final ps = app.pages;
        if (i < 1 || i > ps.length) return false;
        app.showPage(ps[i - 1].id);
        return true;
      },
    );
    _action('/oscqontrol/pages/next', 'The next page', () => _step(1));
    _action('/oscqontrol/pages/prev', 'The previous page', () => _step(-1));
    final taken = <String>{'next', 'prev'};
    for (final p in pages) {
      final key = _unique(slug(p.name), taken);
      _action(
        '/oscqontrol/pages/$key',
        'Show ${p.name}',
        () => app.showPage(p.id),
      );
    }
    final names = app.store.viewNames;
    tree.addNode(
      '/oscqontrol/view',
      's',
      description: 'The view shown',
      vals: names,
      get: () => [app.store.activeView],
      set: (v) {
        if (v.isEmpty || v[0] is! String) return false;
        app.store.recallView(v[0] as String);
        return true;
      },
    );
    _action('/oscqontrol/views/next', 'The next view', () => _stepView(1));
    _action('/oscqontrol/views/prev', 'The previous view', () => _stepView(-1));
    final vtaken = <String>{'next', 'prev'};
    for (final n in names) {
      final key = _unique(slug(n), vtaken);
      _action(
        '/oscqontrol/views/$key',
        'Show the view $n',
        () => app.store.recallView(n),
      );
    }
    final byId = {for (final c in app.store.controls) c.id: c};
    final used = <String, Set<String>>{};
    for (final c in app.store.controls) {
      if (!_exposed(c)) continue;
      final page = topOf(byId, c);
      final pageName = page == 0 ? 'main' : slug(byId[page]?.name ?? 'page');
      final key = _unique(
        c.key.isEmpty ? slug(c.name) : c.key,
        used.putIfAbsent(pageName, () => {}),
      );
      final path = '/oscqontrol/controls/$pageName/$key';
      _paths[path] = c.id;
      _addControl(path, c);
      void listener() => _pushControl(path, c.id);
      _watching[c.id] = listener;
      app.engine.notifierOf(c.id).addListener(listener);
    }
    service
        .notifyStructureChanged(); // whoever listens reads the namespace again
  }

  /// An action with no value.
  void _action(String path, String description, void Function() run) {
    tree.addAction(path, 'N', (_) {
      run();
      return true;
    });
  }

  String _unique(String base, Set<String> taken) {
    var k = base, n = 2;
    while (taken.contains(k)) {
      k = '${base}_${n++}';
    }
    taken.add(k);
    return k;
  }

  int _pageIndex(List<PageRef> pages) {
    final i = pages.indexWhere((p) => p.id == app.pageId);
    return i < 0 ? 1 : i + 1;
  }

  void _step(int d) {
    final ps = app.pages;
    if (ps.isEmpty) return;
    final i = ps.indexWhere((p) => p.id == app.pageId);
    app.showPage(ps[((i < 0 ? 0 : i) + d) % ps.length].id);
  }

  void _stepView(int d) {
    final names = app.store.viewNames;
    if (names.isEmpty) return;
    final i = names.indexOf(app.store.activeView);
    app.store.recallView(
      names[((i < 0 ? (d > 0 ? -1 : 0) : i) + d) % names.length],
    );
  }

  /// A widget as a node of the device: read, it is what the widget shows now; written, it goes to the device the widget shows.
  void _addControl(String path, Control c) {
    final id = c.id;
    Control? now() => app.store.byId(id);
    List<double> shown() {
      final x = now();
      return x == null ? const [0.0] : app.engine.numbers(x);
    }

    final access = c.signal || c.readOnly ? 1 : 3;
    switch (c.kind) {
      case ControlKind.slider:
        tree.addNode(
          path,
          'f',
          description: c.name,
          access: access,
          min: [c.min],
          max: [c.max],
          defaults: [c.def],
          get: () => [shown().first],
          set: (v) {
            final x = now();
            if (x == null || v.isEmpty || v[0] is! num) return false;
            app.engine.external(x, [(v[0] as num).toDouble()]);
            return true;
          },
        );
      case ControlKind.toggle:
        tree.addNode(
          path,
          'T',
          description: c.name,
          access: access,
          defaults: [false],
          get: () => [shown().first >= 0.5],
          set: (v) {
            final x = now();
            if (x == null || v.isEmpty) return false;
            app.engine.external(x, [
              v[0] == true || (v[0] is num && v[0] != 0) ? 1 : 0,
            ]);
            return true;
          },
        );
      case ControlKind.choice:
        tree.addNode(
          path,
          's',
          description: c.name,
          access: access,
          vals: List.of(c.choices),
          get: () {
            final x = now();
            final i = shown().first.round();
            return [
              x != null && i >= 0 && i < x.choices.length ? x.choices[i] : '',
            ];
          },
          set: (v) {
            final x = now();
            if (x == null || v.isEmpty) return false;
            final k = x.choices.indexOf('${v[0]}');
            if (k < 0) return false;
            app.engine.external(x, [k.toDouble()]);
            return true;
          },
        );
      case ControlKind.text:
        tree.addNode(
          path,
          's',
          description: c.name,
          access: access,
          get: () {
            final x = now();
            return [x == null ? '' : app.engine.textOf(x)];
          },
          set: (v) {
            final x = now();
            if (x == null || v.isEmpty || v[0] is! String) return false;
            return app.engine.setText(x, v[0] as String);
          },
        );
      case ControlKind.button:
        tree.addAction(path, 'N', (_) {
          final x = now();
          if (x == null) return false;
          app.engine.press(x, true);
          Timer(
            const Duration(milliseconds: 60),
            () => app.engine.press(x, false),
          );
          return true;
        });
      case ControlKind.pad:
        tree.addNode(
          path,
          'ff',
          description: c.name,
          access: access,
          min: [c.min, c.min],
          max: [c.max, c.max],
          defaults: [c.def, c.def],
          get: () {
            final n = shown();
            return [n[0], n.length > 1 ? n[1] : n[0]];
          },
          set: (v) {
            final x = now();
            if (x == null || v.length < 2 || v[0] is! num || v[1] is! num) {
              return false;
            }
            app.engine.external(x, [
              (v[0] as num).toDouble(),
              (v[1] as num).toDouble(),
            ]);
            return true;
          },
        );
      default:
        break;
    }
  }

  /// A widget's value changed: whoever listens to its node is told.
  void _pushControl(String path, int id) {
    final c = app.store.byId(id);
    if (c == null) return;
    switch (c.kind) {
      case ControlKind.slider:
      case ControlKind.toggle:
      case ControlKind.choice:
      case ControlKind.pad:
      case ControlKind.text:
        tree.changed(path);
      default:
        break;
    }
  }

  /// The page and view shown, told to whoever listens.
  void _pump() {
    tree.changed('/oscqontrol/page');
    tree.changed('/oscqontrol/view');
  }
}
