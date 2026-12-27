// The page of controls, served to any browser of the network (a phone, a tablet, another computer): the same page the Pixel Stereo
// desktop applications serve (assets/web/controls.html, made by tool/extract_web_page.py), live both ways over a WebSocket.
//
// Two pages: the controls alone at /control, and at / the front page (assets/web/shell.html: the devices and their
// namespaces beside the controls page, the file, the preferences; web_shell.dart). The front page manages the application:
// it is answered on this computer, and on another one only when a code is set.
//
// The server itself is pxs-core's (PxsControlHub, pxs/core/controls/hub.h: HTTP, the code, the origin, the WebSocket, the protocol, how
// fast a client may talk, what each has been told). Here: the port and its sockets, what the hub is told of the app, and what a page
// asks, done by the same engine as a finger on the screen (so the free limit, the locked tiles, the filters and the physics hold here
// too). No encryption: the code and the values cross the network in clear, as OSC does.
//
// The front page sends {"t":"hello"}, then what web_shell.dart takes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pxs_flutter/pxs_flutter.dart' show PxsControlHub;

import '../core/control.dart';
import '../core/json.dart';
import '../state/app_state.dart';
import 'web_shell.dart';

/// The port the page is on by default: a stable address (a bookmark, a tablet). 47801 and 47802 are the OSC and OSCQuery of the app.
const defaultWebPort = 47800;

/// A connection: the hub knows it by [id].
class _Client {
  _Client(this.id, this.socket, this.local);
  final int id;
  final Socket socket;
  final bool local; // it is on this computer
  bool greeted =
      false; // it has said something: the hub knows whether it is a WebSocket
  final Map<int, int> held =
      {}; // control id -> when it was last moved by this hand (ms)
  final Set<int> pressed = {}; // the buttons it holds down
  bool shell = false; // a front page: told of the devices, not of the controls
  bool locked = false; // a front page that may not manage: told nothing
  int watch = 0; // the tile whose filters it shows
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

  final PxsControlHub _hub = PxsControlHub()
    ..setOptions(
      name: 'OSCQontrol',
      nameParts: 2,
      maxClients: 64,
      maxFrame: 16 << 20, // the front page opens a file with one message
      pingInterval: 5000, // a phone that is gone does not say so
    );
  final Stopwatch _clock = Stopwatch()..start();
  ServerSocket? _server;
  Timer? _timer;
  final Map<int, _Client> _clients = {}; // by the hub's id
  int _count = 0;
  String _pin = '';
  late _Page _front, _controls;
  int? _revision; // of the list the hub was last told
  final Map<int, List<double>> _told = {}; // the numbers it was last told
  String status = 'The web page is off';

  int get _now => _clock.elapsedMilliseconds;
  bool get running => _server != null;
  int get port => _server?.port ?? 0;
  int get clientCount => _count;
  String get pin => _pin;

  static bool pinValid(String pin) => PxsControlHub.pinValid(pin);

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
      _server = await ServerSocket.bind(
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
    _hub
      ..setPin(pin)
      ..setFrontPage(_front.html, _front.csp)
      ..setPage(_controls.html, _controls.csp, frameable: true);
    _server!.listen(_accept, onError: (Object _) {});
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) => _tick());
    status =
        'Web page on port ${_server!.port}${pin.isEmpty ? ' (no code)' : ''}';
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    final server = _server;
    _server = null;
    for (final c in _clients.values.toList()) {
      _gone(c);
      c.socket.destroy();
    }
    if (server != null) _hub.reset();
    await server?.close();
    status = 'The web page is off';
    notifyListeners();
  }

  // ---- the sockets

  Future<void> _accept(Socket socket) async {
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    final String peer;
    var local = false;
    try {
      final from = socket.remoteAddress;
      peer = from.address;
      local = await _isLocal(from);
    } on Object {
      return socket.destroy(); // gone already, or not known where from
    }
    final id = running ? _hub.open(peer, _now) : 0;
    if (id == 0) return socket.destroy();
    socket.setOption(SocketOption.tcpNoDelay, true);
    final c = _clients[id] = _Client(id, socket, local);
    socket.listen(
      (data) {
        if (!_clients.containsKey(id)) return;
        if (!c.greeted) _tell(); // its first picture is of now
        c.greeted = true;
        _hub.receive(id, data, _now);
        _pump();
      },
      onError: (Object _) {},
      onDone: () {
        _gone(c);
        socket.destroy();
      },
    );
  }

  void _gone(_Client c) {
    if (_clients.remove(c.id) == null) return;
    _hub.closed(c.id);
    _release(c);
    _counted();
  }

  void _counted() {
    final n = _hub.clients;
    if (n == _count) return;
    _count = n;
    notifyListeners();
  }

  /// After any call to the hub: what the clients asked is done, then what it has for them is written.
  void _pump() {
    for (final (id, message) in _hub.messages()) {
      final c = _clients[id];
      if (c != null) _take(c, message);
    }
    for (final o in _hub.drain()) {
      final c = _clients[o.client];
      if (c == null) continue;
      if (o.bytes.isNotEmpty) c.socket.add(o.bytes);
      if (!o.close) continue;
      _gone(c);
      unawaited(
        c.socket
            .close()
            .timeout(const Duration(seconds: 5))
            .then<void>((_) {}, onError: (Object _) {})
            .whenComplete(c.socket.destroy),
      );
    }
    _counted();
  }

  // ---- what the page is told

  void _send(_Client c, Map<String, Object?> message) =>
      _hub.send(c.id, jsonEncode(message));

  /// To every front page.
  void _say(String text) {
    for (final c in _clients.values) {
      if (c.shell) _send(c, {'t': 'say', 'text': text});
    }
  }

  /// A front page: the devices and the namespaces that changed.
  void _pushShell(_Client c, String devices, Map<int, String?> trees) {
    if (devices != c.devices) {
      c.devices = devices;
      _hub.send(c.id, devices);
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
      if (tree != null) _hub.send(c.id, tree);
    }
  }

  /// What the hub is told of the app: it tells each page what that page has not got.
  void _tell() {
    final prefs = app.prefs;
    _hub
      ..setOptions(
        sizes: prefs.sizes,
        inspectorAlways: prefs.inspectorAlways,
        sharedPage: prefs.sharedPages,
      )
      ..setCurrentPage(app.pageId);
    final list = app.store.controls;
    if (_revision != app.store.revision) {
      _revision = app.store.revision;
      _told.clear();
      _hub.setControls([for (final c in list) _described(c)]);
    }
    for (final c in list) {
      final n = app.engine.numbers(c);
      final before = _told[c.id];
      if (before != null && listEquals(before, n)) continue;
      _told[c.id] = List.of(n);
      if (c.kind == ControlKind.text) {
        _hub.setText(c.id, app.engine.textOf(c));
      } else {
        _hub.setNumbers(c.id, n);
      }
    }
  }

  /// A control as it is saved, and what the page is told besides.
  Json _described(Control c) {
    final o = c.toJson();
    if (app.engine.canReset(c)) o['reset'] = true;
    if (c.targets.isNotEmpty) {
      o['targets'] = [
        for (final t in c.targets) {...t.toJson(), 'label': t.label},
      ];
    }
    return o;
  }

  /// Every 50 ms: what changed in the app, to the pages.
  void _tick() {
    if (_count > 0) {
      final now = _now;
      for (final c in _clients.values) {
        // the hand is gone without a word (a lost connection): the control is let go
        for (final id in c.held.keys.toList()) {
          if (now - c.held[id]! <= 4000) continue;
          final k = app.store.byId(id);
          if (k != null) app.engine.end(k);
          c.held.remove(id);
        }
        if (c.watch == 0) continue;
        final trace = app.engine.filters.trace(c.watch);
        if (trace != null) _hub.setTrace(c.watch, trace.$1, trace.$2);
      }
      _tell();
      final shells = _clients.values.where((c) => c.shell).toList();
      if (shells.isNotEmpty) {
        final devices = jsonEncode(_shell.devicesMessage());
        final trees = <int, String?>{}; // written once, for every front page
        for (final c in shells) {
          _pushShell(c, devices, trees);
        }
      }
    }
    _hub.tick(_now);
    _pump();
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
      if (k != null && !_clients.values.any((x) => x.pressed.contains(id))) {
        app.engine.press(k, false);
      }
    }
    c.pressed.clear();
  }

  List<double> _numbers(Object? v, int max) => [
    if (v is List)
      for (final x in v.take(max))
        if (x is num) x.toDouble(),
  ];

  void _take(_Client c, Json o) {
    final type = o['t'];
    int idOf(Object? v) => v is String ? int.tryParse(v) ?? 0 : 0;
    final id = idOf(o['id']);
    final k = id == 0 ? null : app.store.byId(id);
    if (type == 'hello') {
      _hub.leaveControls(c.id);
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
          o,
          reply: (m) => _send(c, m),
          say: _say,
        );
        if (done && type == 'setPrefs') {
          for (final other in _clients.values) {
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
          app.update(k.id, (t) => t.edit(mapOf(o['props'])), coalesce: 'web');
        }
      case 'physicsWidget':
        final key = o['key'];
        if (k != null && key is String) app.addPhysics(k.id, key);
      case 'watch':
        c.watch = id;
      case 'drop':
        _shell.drop(
          o,
          reply: (m) {
            // the question goes to the front page that holds this one
            for (final other in _clients.values) {
              if (other.shell) _send(other, m);
            }
          },
          say: _say,
        );
      case 'hb':
        // the page still holds what it holds: a hand that rests on a control sends nothing else
        final now = _now;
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
        c.held[k.id] = _now;
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    _hub.dispose();
    super.dispose();
  }
}
