// The page of controls, served to any browser of the network (a phone, a tablet, another computer): the same page the Pixel Stereo
// desktop applications serve (assets/web/controls.html, made by tool/extract_web_page.py), live both ways over a WebSocket.
//
// Two pages: the controls alone at /control, and at / the front page (assets/web/shell.html: the devices and their
// namespaces beside the controls page, the file, the preferences; web_shell.dart). The front page manages the application:
// it is answered on this computer, and on another one only when a code is set.
//
// What it is, and is not: it shows the controls of the app and moves them, through the same engine as a finger on the screen (so the
// free limit, the locked tiles, the filters and the physics hold here too). It asks a code (the "PIN": 4 to 32 letters or digits, or
// none), compared in constant time; a machine that gets it wrong eight times is refused for a minute. A WebSocket is accepted only from
// the page this server served (same origin); the page's script and style are the only code its Content-Security-Policy allows. No
// encryption: the PIN and the values cross the network in clear, as OSC does.
//
// Protocol (text frames, JSON), the one of pxs-qt's controls server (src/controls/pxs/Server.h):
//   GET /              the front page      GET /control   the controls page      GET /info   {"pin":true|false}            GET /ws?pin=<PIN>   upgrade to a WebSocket
//   server -> {"t":"controls", ..., "list":[wire of each control]}   at connection, and when a control is added, removed or shaped
//   server -> {"t":"values","v":{"<id>":<number>|[numbers]}}         what changed          {"t":"page","id":".."}  the page shown
//   client -> {"t":"set","id":..,"v":n} {"t":"point","id":..,"xy":[x,y]} {"t":"points"|"multi"|"adsr","id":..,"v":[..]} {"t":"color","id":..,"rgb":[..]} {"t":"text","id":..,"v":".."}
//             {"t":"rel","id":..,"i":ball}   {"t":"reset","id":..}   {"t":"showPage","id":..}   {"t":"undo"} {"t":"redo"}
//             {"t":"layout","items":{"<id>":{"x","y","w","h"}}}   {"t":"remove","id":..|"ids":[..]}   {"t":"copy"|"cut","ids":[..]} {"t":"paste","page":..}
//             {"t":"hb","ids":["..",".."]}   every second, the controls a hand holds
//             {"t":"edit","id":..,"props":{…}}   {"t":"physicsWidget","id":..,"key":..}   {"t":"watch","id":..}   {"t":"drop","data":..}
//   front page -> {"t":"hello"} then what web_shell.dart takes
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../core/control.dart';
import '../core/json.dart';
import '../state/app_state.dart';
import 'web_edit.dart';
import 'web_shell.dart';

/// The port the page is on by default: a stable address (a bookmark, a tablet). 47801 and 47802 are the OSC and OSCQuery of the app.
const defaultWebPort = 47800;

/// How a control is told to the page (`Control::wireJson` of pxs-qt): its definition and its value now.
Map<String, Object?> controlWire(AppState app, Control c) {
  final o = <String, Object?>{
    'id': '${c.id}',
    'name': c.name,
    'key': c.key,
    'kind': c.kind.key,
    'span': c.span,
  };
  if (c.group != 0) o['group'] = '${c.group}';
  if ((c.bound || c.physTarget != 0) && c.boundLabel.isNotEmpty) {
    o['dest'] = c.boundLabel;
  }
  if (c.signal) o['signal'] = true;
  if (c.readOnly) o['ro'] = true;
  if (c.ownRange) o['ownRange'] = true;
  if (c.targets.isNotEmpty) {
    o['dest'] = '${c.targets.length} target${c.targets.length == 1 ? '' : 's'}';
  }
  if (app.engine.canReset(c)) o['reset'] = true;
  if (c.targets.isNotEmpty) {
    o['targets'] = [
      for (final t in c.targets)
        {
          'path': t.path,
          'label': t.label,
          'min': t.outMin,
          'max': t.outMax,
          'curve': t.curve,
          'axis': t.axis,
        },
    ];
    if (c.feedback >= 0) o['feedback'] = c.feedback;
  }
  if (c.widget.isNotEmpty) o['widget'] = c.widget;
  if (c.accent.isNotEmpty) o['accent'] = c.accent;
  if (c.curve != 1) o['curve'] = c.curve;
  if (c.filters.isNotEmpty) o['filters'] = c.filters;
  if (c.physical) o['physics'] = c.physics.toJson();
  if (c.gw > 0 && c.gh > 0) {
    o['layout'] = {'x': c.gx, 'y': c.gy, 'w': c.gw, 'h': c.gh};
  }
  final n = app.engine.numbers(c);
  double at(int i, double d) => i < n.length ? n[i] : d;
  switch (c.kind) {
    case ControlKind.group:
      o['columns'] = c.columns;
    case ControlKind.points:
      o['count'] = c.count;
      o['min'] = c.min;
      o['max'] = c.max;
      o['points'] = [
        for (var i = 0; i + 1 < n.length; i += 2) [n[i], n[i + 1]],
      ];
      if (c.balls.isNotEmpty) {
        o['balls'] = [for (final b in c.balls) b.toJson()];
      }
    case ControlKind.multi:
      o['count'] = c.count;
      o['min'] = c.min;
      o['max'] = c.max;
      o['step'] = c.step;
      o['values'] = n;
    case ControlKind.adsr:
      o['max'] = c.max;
      o['adsr'] = [for (var i = 0; i < 4; i++) at(i, c.adsr[i])];
    case ControlKind.pad:
      o['min'] = c.min;
      o['max'] = c.max;
      o['x'] = at(0, c.value);
      o['y'] = at(1, c.value2);
    case ControlKind.slider:
      o['min'] = c.min;
      o['max'] = c.max;
      o['step'] = c.step;
      o['unit'] = c.unit;
      o['value'] = at(0, c.value);
    case ControlKind.choice:
      o['choices'] = c.choices;
      o['value'] = at(0, c.value);
    case ControlKind.toggle:
    case ControlKind.button:
      o['value'] = at(0, c.value);
    case ControlKind.color:
      o['rgb'] = [for (var i = 0; i < 3; i++) at(i, c.rgb[i])];
    case ControlKind.text:
      o['value'] = app.engine.textOf(c);
  }
  return o;
}

/// What the page is told changed: a number, or the numbers of a color, a pad, an envelope, a row of sliders, the points of a pad.
Object? _valueWire(AppState app, Control c) {
  final n = app.engine.numbers(c);
  return switch (c.kind) {
    ControlKind.color ||
    ControlKind.pad ||
    ControlKind.adsr ||
    ControlKind.multi ||
    ControlKind.points => n,
    ControlKind.text => app.engine.textOf(c), // words go as they are
    _ => n.isEmpty ? 0 : n.first,
  };
}

class _Client {
  _Client(this.socket, this.revision);
  final WebSocket socket;
  int? revision; // of the list this page was last sent (null: not yet)
  final Map<int, List<double>> sent = {};
  double budget = 300; // messages it may still send: 300 a second
  final Map<int, int> held =
      {}; // control id -> when it was last moved by this hand (ms)
  final Set<int> pressed = {}; // the buttons it holds down
  final Map<String, Map<Object?, Object?>> late =
      {}; // past the budget: the last word on each control, taken as soon as it allows
  bool local = false; // it is on this computer
  bool shell = false; // a front page: told of the devices, not of the controls
  bool locked = false; // a front page that may not manage: told nothing
  int watch = 0; // the tile whose filters it shows
  String watched = '';
  String devices = '';
  final Map<int, String> trees =
      {}; // device id -> the form of its tree last sent
}

typedef _Page = ({String html, String csp});

class WebServer extends ChangeNotifier {
  WebServer(this.app, {Future<bool> Function(InternetAddress from)? isLocal})
    : _isLocal = isLocal ?? _onThisComputer;

  final AppState app;
  final Future<bool> Function(InternetAddress from) _isLocal;
  late final WebShell _shell = WebShell(app);

  /// The interfaces are asked at each connection: a network comes and goes.
  static Future<bool> _onThisComputer(InternetAddress from) async {
    if (isOwn(from, const [])) return true;
    final interfaces = await NetworkInterface.list(includeLinkLocal: true);
    return isOwn(from, [for (final i in interfaces) ...i.addresses]);
  }

  /// Whether a connection comes from this computer: loopback, or one of its own addresses (the page opened by the
  /// address the application shows). Another machine cannot hold a connection under an address of this one.
  static bool isOwn(InternetAddress from, List<InternetAddress> own) {
    // IPv4 on a dual-stack socket, and without the interface an IPv6 link-local address is on
    String bare(InternetAddress a) => a.address
        .replaceFirst(RegExp(r'^::ffff:(?=\d+\.)'), '')
        .split('%')
        .first;
    final address = bare(from);
    return from.isLoopback ||
        address.startsWith('127.') ||
        own.any((a) => bare(a) == address);
  }

  HttpServer? _http;
  Timer? _timer;
  final Set<_Client> _clients = {};
  final Map<String, ({int wrong, DateTime until})> _guards = {};
  String _pin = '';
  late _Page _front, _controls;
  int _page = 0;
  String status = 'The web page is off';

  bool get running => _http != null;
  int get port => _http?.port ?? 0;
  int get clientCount => _clients.length;
  String get pin => _pin;

  /// 4 to 32 letters or digits: it travels in an address.
  static bool pinValid(String pin) =>
      pin.length >= 4 &&
      pin.length <= 32 &&
      RegExp(r'^[A-Za-z0-9]+$').hasMatch(pin);

  /// Whether a `Host` header names this machine by an address or a local name, and not by a domain someone could point here
  /// (DNS rebinding: a page on `evil.example`, whose name is then made to resolve to this machine, would pass the origin check
  /// since its Origin and its Host are the same). Allowed: an IP literal, `localhost`, `*.local`, or a name without a dot.
  static bool hostAllowed(String? header) {
    if (header == null || header.isEmpty) return false;
    String host;
    if (header.startsWith('[')) {
      final end = header.indexOf(']');
      if (end < 0) return false;
      host = header.substring(1, end);
    } else {
      final colon = header.lastIndexOf(':');
      host = colon < 0 ? header : header.substring(0, colon);
    }
    host = host.toLowerCase();
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    if (host.isEmpty) return false;
    if (InternetAddress.tryParse(host) != null) return true;
    if (host == 'localhost' || host.endsWith('.local')) {
      return RegExp(r'^[a-z0-9.-]+$').hasMatch(host);
    }
    return RegExp(r'^[a-z0-9-]+$')
        .hasMatch(host); // one label: not a public domain
  }

  static String _hash(String s) =>
      "'sha256-${base64.encode(sha256.convert(utf8.encode(s)).bytes)}'";

  /// A page and the policy that lets only its own script and style run.
  static Future<_Page> _load(String asset, String more) async {
    final raw = await rootBundle.loadString(asset);
    final html = raw.replaceFirst('@title', 'OSCQontrol');
    String between(String open, String close) {
      final a = html.indexOf(open) + open.length;
      return html.substring(a, html.indexOf(close, a));
    }

    final style = between('<style>', '</style>');
    final script = between('<script>', '</script>');
    return (
      html: html,
      csp:
          "default-src 'none'; script-src ${_hash(script)}; style-src ${_hash(style)}; "
          "connect-src 'self'; base-uri 'none'; form-action 'none'; $more",
    );
  }

  Future<void> _loadPages() async {
    // the front page frames the controls page, and nothing else frames either
    _front = await _load(
      'assets/web/shell.html',
      "frame-src 'self'; frame-ancestors 'none'",
    );
    _controls = await _load(
      'assets/web/controls.html',
      "frame-ancestors 'self'",
    );
  }

  /// Starts serving. [pin] empty: no code. False when the port is taken or the code is not valid ([status] says why).
  Future<bool> start({int port = defaultWebPort, String pin = ''}) async {
    await stop();
    if (pin.isNotEmpty && !pinValid(pin)) {
      status = 'The code has to be 4 to 32 letters or digits';
      notifyListeners();
      return false;
    }
    try {
      await _loadPages();
      _http = await HttpServer.bind(
        InternetAddress.anyIPv6,
        port,
        v6Only: false,
      );
    } on Object catch (e) {
      status = 'Port $port is not available ($e)';
      notifyListeners();
      return false;
    }
    _pin = pin;
    _page = app.pageId;
    _http!.listen(_onRequest, onError: (Object _) {});
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) => _push());
    status =
        'Web page on port ${_http!.port}${pin.isEmpty ? ' (no code)' : ''}';
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    for (final c in _clients.toList()) {
      unawaited(c.socket.close());
    }
    _clients.clear();
    final http = _http;
    _http = null;
    await http?.close(force: true);
    status = 'The web page is off';
    notifyListeners();
  }

  // ---- HTTP

  static const _secure = {
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'X-Frame-Options': 'DENY',
  };

  void _reply(
    HttpRequest r,
    int status,
    String type,
    String body, {
    bool framed = false,
  }) {
    final h = r.response.headers;
    r.response.statusCode = status;
    h.contentType = ContentType.parse(type);
    _secure.forEach(h.set);
    if (framed) h.set('X-Frame-Options', 'SAMEORIGIN');
    r.response.write(body);
    unawaited(r.response.close());
  }

  bool _constantTimeEquals(String a, String b) {
    final x = utf8.encode(a), y = utf8.encode(b);
    var diff = x.length ^ y.length;
    for (var i = 0; i < x.length; i++) {
      diff |= x[i] ^ (i < y.length ? y[i] : 0);
    }
    return diff == 0;
  }

  Future<void> _onRequest(HttpRequest r) async {
    try {
      final path = r.uri.path;
      if (!hostAllowed(r.headers.value('host'))) {
        return _reply(r, 403, 'text/plain', 'Forbidden');
      }
      if (r.method != 'GET') return _reply(r, 400, 'text/plain', 'Bad Request');
      if (path == '/ws') return await _upgrade(r);
      if (path == '/info') {
        return _reply(
          r,
          200,
          'application/json',
          jsonEncode({'pin': _pin.isNotEmpty}),
        );
      }
      if (path == '/' || path == '/control') {
        final page = path == '/' ? _front : _controls;
        r.response.headers.set('Content-Security-Policy', page.csp);
        return _reply(
          r,
          200,
          'text/html; charset=utf-8',
          page.html,
          framed: path == '/control',
        );
      }
      _reply(r, 404, 'text/plain', 'Not Found');
    } on Object {
      try {
        await r.response.close();
      } on Object {
        // the connection is gone
      }
    }
  }

  Future<void> _upgrade(HttpRequest r) async {
    if (!WebSocketTransformer.isUpgradeRequest(r)) {
      return _reply(r, 400, 'text/plain', 'Bad Request');
    }
    // the page this server served, and no other
    final origin = r.headers.value('origin');
    if (origin != null) {
      final host = r.headers.value('host') ?? '';
      if (Uri.tryParse(origin)?.authority != host) {
        return _reply(r, 403, 'text/plain', 'Forbidden');
      }
    }
    if (_pin.isNotEmpty) {
      final from = r.connectionInfo?.remoteAddress.address ?? '';
      final guard = _guards[from];
      if (guard != null &&
          guard.wrong >= 8 &&
          DateTime.now().isBefore(guard.until)) {
        return _reply(r, 429, 'text/plain', 'Too Many Requests');
      }
      final given = r.uri.queryParameters['pin'] ?? '';
      if (!_constantTimeEquals(given, _pin)) {
        final wrong =
            (guard != null && DateTime.now().isBefore(guard.until)
                ? guard.wrong
                : 0) +
            1;
        _guards[from] = (
          wrong: wrong,
          until: DateTime.now().add(const Duration(minutes: 1)),
        );
        return _reply(r, 403, 'text/plain', 'Forbidden');
      }
      _guards.remove(from);
    }
    if (_clients.length >= 64) {
      return _reply(r, 429, 'text/plain', 'Too Many Requests');
    }
    final from = r.connectionInfo?.remoteAddress;
    var local = false;
    if (from != null) {
      try {
        local = await _isLocal(from);
      } on Object {
        local = false; // not known to be this computer
      }
    }
    final socket = await WebSocketTransformer.upgrade(r);
    socket.pingInterval = const Duration(seconds: 5); // a phone that is gone does not say so
    final client = _Client(socket, null)..local = local;
    _clients.add(client);
    notifyListeners();
    socket.listen(
      (data) {
        if (data is String) _onMessage(client, data);
      },
      onDone: () {
        _clients.remove(client);
        _release(client);
        notifyListeners();
      },
      onError: (Object _) {},
      cancelOnError: true,
    );
    _sendControls(client);
  }

  // ---- what the page is told

  late final Map<String, Object?> _catalog = filterCatalog();

  void _send(_Client c, Map<String, Object?> message) =>
      c.socket.add(jsonEncode(message));

  /// To every front page.
  void _say(String text) {
    for (final c in _clients) {
      if (c.shell) _send(c, {'t': 'say', 'text': text});
    }
  }

  /// A front page: the devices and the namespaces that changed.
  void _pushShell(_Client c, String devices, Map<int, String?> trees) {
    if (devices != c.devices) {
      c.devices = devices;
      c.socket.add(devices);
    }
    c.trees.removeWhere((id, _) => app.devices.device(id) == null);
    for (final d in app.devices.devices) {
      // a tree is only written out again when it changed
      final form = '${identityHashCode(d.client)}:${d.treeRevision}:${d.ready}';
      if (c.trees[d.id] == form) continue;
      c.trees[d.id] = form;
      final tree = trees.putIfAbsent(d.id, () {
        final m = _shell.treeMessage(d);
        return m == null ? null : jsonEncode(m);
      });
      if (tree != null) c.socket.add(tree);
    }
  }

  /// What the filters of the tile a page has open make of its value.
  void _pushStages(_Client c) {
    final trace = app.engine.filters.trace(c.watch);
    if (trace == null) return;
    final frame = jsonEncode({
      't': 'stages',
      'id': '${c.watch}',
      'in': trace.$1,
      'v': trace.$2,
    });
    if (frame == c.watched) return;
    c.watched = frame;
    c.socket.add(frame);
  }

  void _sendControls(_Client c) {
    final list = app.store.controls;
    final msg = jsonEncode({
      't': 'controls',
      'title': 'OSCQontrol',
      'show': false,
      'sizes': app.prefs.sizes,
      'inspector': app.prefs.inspectorAlways ? 'always' : 'onDemand',
      'filters': _catalog,
      'nameParts': 2,
      'sharedPage': app.prefs.sharedPages,
      'page': '${app.pageId}',
      'list': [for (final k in list) controlWire(app, k)],
    });
    c.revision = app.store.revision;
    c.sent
      ..clear()
      ..addEntries([
        for (final k in list) MapEntry(k.id, List.of(app.engine.numbers(k))),
      ]);
    c.socket.add(msg);
  }

  /// Every 50 ms: the list to a page that has not got its latest form, then the values that changed.
  void _push() {
    if (_clients.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (app.pageId != _page) {
      _page = app.pageId;
      if (app.prefs.sharedPages) {
        final frame = jsonEncode({'t': 'page', 'id': '$_page'});
        for (final c in _clients) {
          if (!c.shell && !c.locked) c.socket.add(frame);
        }
      }
    }
    final devices = _clients.any((c) => c.shell)
        ? jsonEncode(_shell.devicesMessage())
        : '';
    final trees = <int, String?>{}; // written once, for every front page
    for (final c in _clients.toList()) {
      c.budget = (c.budget + 15).clamp(0, 300).toDouble();
      while (c.late.isNotEmpty && c.budget >= 1) {
        c.budget--;
        _take(c, c.late.remove(c.late.keys.first)!);
      }
      // the hand is gone without a word (a lost connection): the control is let go
      for (final id in c.held.keys.toList()) {
        if (now - c.held[id]! > 4000) {
          final k = app.store.byId(id);
          if (k != null) app.engine.end(k);
          c.held.remove(id);
        }
      }
      if (c.locked) continue;
      if (c.shell) {
        _pushShell(c, devices, trees);
        continue;
      }
      if (c.watch != 0) _pushStages(c);
      if (c.revision != app.store.revision) {
        _sendControls(c);
        continue;
      }
      final changed = <String, Object?>{};
      for (final k in app.store.controls) {
        final n = app.engine.numbers(k);
        final before = c.sent[k.id];
        if (before != null && listEquals(before, n)) continue;
        c.sent[k.id] = List.of(n);
        changed['${k.id}'] = _valueWire(app, k);
      }
      if (changed.isNotEmpty) {
        c.socket.add(jsonEncode({'t': 'values', 'v': changed}));
      }
    }
  }

  // ---- what the page asks

  void _release(_Client c) {
    for (final id in c.held.keys) {
      final k = app.store.byId(id);
      if (k != null) app.engine.end(k);
    }
    c.held.clear();
    for (final id in c.pressed) {
      // unless another page holds it too
      final k = app.store.byId(id);
      if (k != null && !_clients.any((x) => x.pressed.contains(id))) {
        app.engine.press(k, false);
      }
    }
    c.pressed.clear();
  }

  static const _values = {
    'set', 'point', 'points', 'multi', 'adsr', 'color', 'text', //
  };

  List<double> _numbers(Object? v, int max) => [
    if (v is List)
      for (final x in v.take(max))
        if (x is num) x.toDouble(),
  ];

  void _onMessage(_Client c, String data) {
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    if (c.budget < 1) {
      // faster than any hand, or a network that gives at once what it had kept: a control ends where the hand left it and is
      // let go, what is in between is dropped
      final t = decoded['t'];
      if (t != 'rel' && !_values.contains(t)) return;
      final key = '${decoded['id']}/$t/${decoded['i'] ?? decoded['h']}';
      c.late.remove(key); // the order is that of the last ones
      if (c.late.length < 256) c.late[key] = decoded;
      return;
    }
    c.budget--;
    _take(c, decoded);
  }

  void _take(_Client c, Map<Object?, Object?> o) {
    final type = o['t'];
    int idOf(Object? v) => v is String ? int.tryParse(v) ?? 0 : 0;
    final id = idOf(o['id']);
    final k = id == 0 ? null : app.store.byId(id);
    switch (type) {
      case 'hello':
        if (!c.local && _pin.isEmpty) {
          c.locked = true;
          _send(c, {'t': 'locked'});
        } else {
          c.shell = true;
          _send(c, _shell.prefsMessage());
        }
        return;
    }
    if (c.locked) return;
    if (c.shell) {
      // a front page has no controls of its own
      if (type is String) {
        final done = _shell.handle(
          type,
          mapOf(o),
          reply: (m) => _send(c, m),
          say: _say,
        );
        if (done && type == 'setPrefs') {
          for (final other in _clients) {
            if (other.shell) _send(other, _shell.prefsMessage());
          }
        }
        if (done && type == 'open') c.trees.clear();
      }
      return;
    }
    switch (type) {
      case 'showPage':
        if (id != 0 && app.prefs.sharedPages) app.showPage(id);
      case 'edit':
        if (k != null && o['props'] is Map) {
          app.update(
            k.id,
            (t) => applyProps(t, mapOf(o['props'])),
            coalesce: 'web',
          );
        }
      case 'physicsWidget':
        final key = o['key'];
        if (k != null && key is String) app.addPhysics(k.id, key);
      case 'watch':
        c.watch = id;
        c.watched = '';
      case 'drop':
        _shell.drop(
          mapOf(o),
          reply: (m) {
            // the question goes to the front page that holds this one
            for (final other in _clients) {
              if (other.shell) _send(other, m);
            }
          },
          say: _say,
        );
      case 'hb':
        // the page still holds what it holds: a hand that rests on a control sends nothing else
        final now = DateTime.now().millisecondsSinceEpoch;
        final ids = o['ids'];
        if (ids is List) {
          for (final x in ids.take(64)) {
            final i = idOf(x);
            if (c.held.containsKey(i)) c.held[i] = now;
          }
        }
      case 'undo':
        app.undo();
      case 'redo':
        app.redo();
      case 'reset':
        if (k != null) app.engine.reset(k);
      case 'rel':
        if (k != null) {
          final i = o['i'];
          app.engine.end(k, ball: i is int && i >= 0 ? i : null);
          c.held.remove(k.id);
        }
      case 'set':
        final v = o['v'];
        if (k != null && v is num) _set(c, k, [v.toDouble()]);
      case 'point':
        final xy = _numbers(o['xy'], 2);
        if (k != null && xy.length == 2) _set(c, k, xy);
      case 'points':
        final v = _numbers(o['v'], Control.pointsMax * 2);
        if (k != null && v.isNotEmpty) _set(c, k, v);
      case 'multi':
        final v = _numbers(o['v'], Control.multiMax);
        if (k != null && v.isNotEmpty) _set(c, k, v);
      case 'adsr':
        final v = _numbers(o['v'], 4);
        if (k != null && v.length == 4) _set(c, k, v);
      case 'text':
        final v = o['v'];
        if (k != null && v is String) app.engine.setText(k, v);
      case 'color':
        final v = _numbers(o['rgb'], 3);
        if (k != null && v.length == 3) _set(c, k, v);
      case 'layout':
        final items = o['items'];
        if (items is Map) {
          final places = <int, (int, int, int, int)>{};
          for (final e in items.entries) {
            final p = e.value;
            final i = idOf(e.key);
            if (i != 0 && p is Map && places.length < 512) {
              int n(Object? x, int d) => x is num ? x.toInt() : d;
              places[i] = (
                n(p['x'], 0),
                n(p['y'], 0),
                n(p['w'], 1),
                n(p['h'], 1),
              );
            }
          }
          app.setLayouts(places);
        }
      case 'remove':
        final ids = o['ids'];
        if (ids is List) {
          for (final x in ids.take(256)) {
            final i = idOf(x);
            if (i != 0) app.removeControl(i);
          }
        } else if (id != 0) {
          app.removeControl(id);
        }
      case 'copy' || 'cut':
        final ids = o['ids'];
        if (ids is List) {
          app.selected
            ..clear()
            ..addAll(
              [for (final x in ids.take(256)) idOf(x)].where((i) => i != 0),
            );
          app.copySelected(cut: type == 'cut');
        }
      case 'paste':
        final page = idOf(o['page']);
        app.paste(page: app.pages.any((p) => p.id == page) ? page : null);
    }
  }

  /// The hand moves a control. A button is pressed or let go; what has a state to hold (a fader with physics, a pad) is held until the
  /// page says it let go ('rel'); a switch or a choice is one value, at once.
  void _set(_Client c, Control k, List<double> nums) {
    switch (k.kind) {
      case ControlKind.button:
        final down = nums.first > 0.5;
        down ? c.pressed.add(k.id) : c.pressed.remove(k.id);
        app.engine.press(k, down);
      case ControlKind.toggle || ControlKind.choice:
        app.engine.set(k, nums.first);
      default:
        if (!app.engine.isPressed(k.id)) app.engine.begin(k);
        app.engine.input(k, nums);
        c.held[k.id] = DateTime.now().millisecondsSinceEpoch;
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}
