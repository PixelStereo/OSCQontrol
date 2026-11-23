// Kadran as an OSCQuery device itself, like every Pixel Stereo application: other software (Companion, QLab, a script,
// another Kadran) finds it on the network and drives it.
//   /kadran/page                  the page shown (1, 2, 3...), read and written
//   /kadran/pages/next, prev      the page after, the page before
//   /kadran/pages/<name>          show that page (one per page)
//   /kadran/view                  the view shown (its name), read and written
//   /kadran/views/next, prev      the view after, the view before
//   /kadran/views/<name>          show that view (one per view)
//   /kadran/controls/<page>/<key> the value of a widget: a slider (f), a switch (T), a choice (s), a button (an action), an XY pad (ff).
//                                 Written, it goes to the device the widget shows; read, it is what the widget shows
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nsd/nsd.dart' as nsd;

import '../core/control.dart';
import '../core/layout.dart';
import '../net/discovery.dart';
import '../net/oscquery_server.dart';
import 'app_state.dart';

class KadranDevice {
  KadranDevice(this.app) : server = OscQueryServer(_deviceName());

  final AppState app;
  final OscQueryServer server;
  nsd.Registration? _registration, _oscRegistration;
  String _signature = '';
  Timer? _rebuild;
  final Map<int, VoidCallback> _watching = {};
  final Map<String, int> _paths = {}; // node path -> control id
  bool _started = false;

  static String _deviceName() {
    var h = '';
    try {
      h = Platform.localHostname.replaceAll(RegExp(r'\.local\.?$'), '');
    } on Object {
      h = '';
    }
    return h.isEmpty || h == 'localhost' ? 'OSCKadran' : 'OSCKadran ($h)';
  }

  bool get running => _started;
  String get name => server.name;
  int get httpPort => server.httpPort;
  int get oscPort => server.oscPort;

  /// Is this service of the network Kadran itself?
  bool isSelf(FoundService s) => s.oscQuery
      ? (s.name == (_registration?.service.name ?? server.name) ||
            (s.port == server.httpPort && server.httpPort != 0))
      : (s.port == server.oscPort && server.oscPort != 0);

  Future<void> start() async {
    if (_started) return;
    try {
      try {
        await server.start(httpPort: 47802, oscPort: 47801);
      } on Object {
        await server.stop();
        await server.start();
      }
      _started = true;
      app.selfName = server.name;
      app.selfHttp = server.httpPort;
      app.selfOsc = server.oscPort;
      app.setPrefs(app.prefs);
      app.addListener(_changed);
      app.store.addListener(_changed);
      _build();
      unawaited(_announce());
    } on Object catch (e) {
      debugPrint('Kadran device: not started ($e)');
      await server.stop();
    }
  }

  Future<void> _announce() async {
    try {
      _registration = await nsd.register(
        nsd.Service(
          name: server.name,
          type: '_oscjson._tcp',
          port: server.httpPort,
        ),
      );
      _oscRegistration = await nsd.register(
        nsd.Service(name: server.name, type: '_osc._udp', port: server.oscPort),
      );
    } on Object catch (e) {
      debugPrint('Kadran device: not announced ($e)');
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    app.removeListener(_changed);
    app.store.removeListener(_changed);
    _rebuild?.cancel();
    for (final e in _watching.entries) {
      app.engine.notifierOf(e.key).removeListener(e.value);
    }
    _watching.clear();
    try {
      if (_registration != null) await nsd.unregister(_registration!);
      if (_oscRegistration != null) await nsd.unregister(_oscRegistration!);
    } on Object {
      // already gone
    }
    _registration = _oscRegistration = null;
    await server.stop();
    server.root.children.clear();
    app.selfHttp = app.selfOsc = 0;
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
          '${c.id}:${c.group}:${c.key}:${c.kind.name}:${c.choices.join(',')}:${c.min}:${c.max};',
        );
      }
    }
    return b.toString();
  }

  static bool _exposed(Control c) => const {
    ControlKind.slider,
    ControlKind.toggle,
    ControlKind.choice,
    ControlKind.button,
    ControlKind.pad,
  }.contains(c.kind);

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
    server.clearBelow('/kadran');
    final pages = app.pages;
    server.add(
      '/kadran/page',
      type: 'i',
      min: 1,
      max: pages.isEmpty ? 1 : pages.length.toDouble(),
      value: [_pageIndex(pages)],
      description: 'The page shown',
      onSet: (v) {
        final i = v.isNotEmpty && v[0] is num ? (v[0] as num).round() : 0;
        final ps = app.pages;
        if (i >= 1 && i <= ps.length) app.showPage(ps[i - 1].id);
      },
    );
    server.add(
      '/kadran/pages/next',
      type: 'N',
      access: 2,
      description: 'The next page',
      onSet: (_) => _step(1),
    );
    server.add(
      '/kadran/pages/prev',
      type: 'N',
      access: 2,
      description: 'The previous page',
      onSet: (_) => _step(-1),
    );
    final taken = <String>{'next', 'prev'};
    for (final p in pages) {
      final key = _unique(slug(p.name), taken);
      server.add(
        '/kadran/pages/$key',
        type: 'N',
        access: 2,
        description: 'Show ${p.name}',
        onSet: (_) => app.showPage(p.id),
      );
    }
    final names = app.store.viewNames;
    server.add(
      '/kadran/view',
      type: 's',
      vals: names.isEmpty ? null : names,
      value: [app.store.activeView],
      description: 'The view shown',
      onSet: (v) {
        if (v.isNotEmpty && v[0] is String) {
          app.store.recallView(v[0] as String);
        }
      },
    );
    server.add(
      '/kadran/views/next',
      type: 'N',
      access: 2,
      onSet: (_) => _stepView(1),
    );
    server.add(
      '/kadran/views/prev',
      type: 'N',
      access: 2,
      onSet: (_) => _stepView(-1),
    );
    final vtaken = <String>{'next', 'prev'};
    for (final n in names) {
      final key = _unique(slug(n), vtaken);
      server.add(
        '/kadran/views/$key',
        type: 'N',
        access: 2,
        description: 'Show the view $n',
        onSet: (_) => app.store.recallView(n),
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
      final path = '/kadran/controls/$pageName/$key';
      _paths[path] = c.id;
      _addControl(path, c);
      void listener() => _pushControl(path, c.id);
      _watching[c.id] = listener;
      app.engine.notifierOf(c.id).addListener(listener);
    }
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

  void _addControl(String path, Control c) {
    final id = c.id;
    Control? now() => app.store.byId(id);
    switch (c.kind) {
      case ControlKind.slider:
        server.add(
          path,
          type: 'f',
          min: c.min,
          max: c.max,
          value: [app.engine.raw(c).first],
          description: c.name,
          access: c.signal || c.readOnly ? 1 : 3,
          onSet: (v) {
            final x = now();
            if (x != null && v.isNotEmpty && v[0] is num) {
              app.engine.external(x, [(v[0] as num).toDouble()]);
            }
          },
        );
      case ControlKind.toggle:
        server.add(
          path,
          type: 'T',
          value: [app.engine.raw(c).first >= 0.5],
          description: c.name,
          access: c.signal || c.readOnly ? 1 : 3,
          onSet: (v) {
            final x = now();
            if (x != null && v.isNotEmpty) {
              app.engine.external(x, [
                v[0] == true || (v[0] is num && v[0] != 0) ? 1 : 0,
              ]);
            }
          },
        );
      case ControlKind.choice:
        final i = app.engine.raw(c).first.round();
        server.add(
          path,
          type: 's',
          vals: List.of(c.choices),
          value: [i >= 0 && i < c.choices.length ? c.choices[i] : ''],
          description: c.name,
          onSet: (v) {
            final x = now();
            if (x == null || v.isEmpty) return;
            final k = x.choices.indexOf('${v[0]}');
            if (k >= 0) app.engine.external(x, [k.toDouble()]);
          },
        );
      case ControlKind.button:
        server.add(
          path,
          type: 'N',
          access: 2,
          description: c.name,
          onSet: (_) {
            final x = now();
            if (x == null) return;
            app.engine.press(x, true);
            Timer(
              const Duration(milliseconds: 60),
              () => app.engine.press(x, false),
            );
          },
        );
      case ControlKind.pad:
        final n = app.engine.raw(c);
        server.add(
          path,
          type: 'ff',
          min: c.min,
          max: c.max,
          value: [n[0], n[1]],
          description: c.name,
          onSet: (v) {
            final x = now();
            if (x != null && v.length >= 2 && v[0] is num && v[1] is num) {
              app.engine.external(x, [
                (v[0] as num).toDouble(),
                (v[1] as num).toDouble(),
              ]);
            }
          },
        );
      default:
        break;
    }
  }

  void _pushControl(String path, int id) {
    final c = app.store.byId(id);
    if (c == null) return;
    final n = app.engine.numbers(c);
    switch (c.kind) {
      case ControlKind.slider:
        server.set(path, [n.first]);
      case ControlKind.toggle:
        server.set(path, [n.first >= 0.5]);
      case ControlKind.choice:
        final i = n.first.round();
        server.set(path, [i >= 0 && i < c.choices.length ? c.choices[i] : '']);
      case ControlKind.pad:
        if (n.length > 1) server.set(path, [n[0], n[1]]);
      default:
        break;
    }
  }

  /// The page and view shown, told to whoever listens.
  void _pump() {
    final pages = app.pages;
    server.set('/kadran/page', [_pageIndex(pages)]);
    server.set('/kadran/view', [app.store.activeView]);
  }
}
