// An OSCQuery device: a tree of parameters served over HTTP (the namespace, ?VALUE, ?HOST_INFO), a WebSocket that pushes
// the values it is asked to LISTEN to, and a UDP socket that takes OSC. Kadran is one itself (its pages, views and
// controls), and a small fake device for trying it all is made with the same code. Pure Dart: no Flutter here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/json.dart';
import '../core/osc.dart';

class ServerNode {
  ServerNode(this.name, this.path);

  final String name;
  final String path;
  final Map<String, ServerNode> children = {};
  String type = '';
  int access = 0; // 1 read, 2 write, 3 both
  String description = '';
  double? min, max;
  List<String>? vals;
  List<Object?> value = const [];
  List<Object?> defaultValue =
      const []; // DEFAULT_VALUE: what a reset is, a client writes it
  void Function(List<Object?> values)? onSet;

  bool get isLeaf => type.isNotEmpty;

  Json toJson() {
    final o = <String, dynamic>{'FULL_PATH': path.isEmpty ? '/' : path};
    if (description.isNotEmpty) o['DESCRIPTION'] = description;
    if (isLeaf) {
      o['TYPE'] = type;
      o['ACCESS'] = access;
      if (min != null && max != null) {
        final n = type.length.clamp(1, 8);
        o['RANGE'] = [
          for (var i = 0; i < n; i++) {'MIN': min, 'MAX': max},
        ];
      } else if (vals != null) {
        o['RANGE'] = [
          {'VALS': vals},
        ];
      }
      if (access & 1 != 0 && value.isNotEmpty) o['VALUE'] = value;
      if (defaultValue.isNotEmpty) o['DEFAULT_VALUE'] = defaultValue;
    } else {
      o['ACCESS'] = 0;
      o['CONTENTS'] = {for (final c in children.values) c.name: c.toJson()};
    }
    return o;
  }
}

class _WsClient {
  _WsClient(this.socket);
  final WebSocket socket;
  final Set<String> listening = {};
}

class OscQueryServer {
  OscQueryServer(this.name);

  String name;
  final ServerNode root = ServerNode('', '');
  HttpServer? _http;
  RawDatagramSocket? _udp;
  final List<_WsClient> _clients = [];
  Timer? _structure;

  int get httpPort => _http?.port ?? 0;
  int get oscPort => _udp?.port ?? 0;
  bool get running => _http != null;

  /// Something other than a device set a value (a message came in): told to whom listens.
  void Function(String path, List<Object?> values)? onRemoteSet;

  // ---- the tree

  ServerNode? find(String path) {
    var n = root;
    for (final part in path.split('/')) {
      if (part.isEmpty) continue;
      final c = n.children[part];
      if (c == null) return null;
      n = c;
    }
    return n;
  }

  /// A node of the tree (the containers on its way are made).
  ServerNode add(
    String path, {
    String type = '',
    int access = 3,
    double? min,
    double? max,
    List<String>? vals,
    List<Object?> value = const [],
    List<Object?> defaultValue = const [],
    String description = '',
    void Function(List<Object?> values)? onSet,
  }) {
    var n = root;
    var p = '';
    for (final part in path.split('/')) {
      if (part.isEmpty) continue;
      p += '/${_clean(part)}';
      n = n.children.putIfAbsent(
        _clean(part),
        () => ServerNode(_clean(part), p),
      );
    }
    n
      ..type = type
      ..access = access
      ..min = min
      ..max = max
      ..vals = vals
      ..value = value
      ..defaultValue = defaultValue
      ..description = description
      ..onSet = onSet;
    _structureChanged();
    return n;
  }

  static String _clean(String s) =>
      s.replaceAll(RegExp(r'[\s#*,?\[\]{}/]'), '_');

  bool remove(String path) {
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return false;
    var n = root;
    for (final part in parts.take(parts.length - 1)) {
      final c = n.children[part];
      if (c == null) return false;
      n = c;
    }
    final gone = n.children.remove(parts.last) != null;
    if (gone) _structureChanged();
    return gone;
  }

  void clearBelow(String path) {
    final n = find(path);
    if (n == null || n.children.isEmpty) return;
    n.children.clear();
    _structureChanged();
  }

  /// A value changed here: told to every client that listens to it.
  void set(String path, List<Object?> values) {
    final n = find(path);
    if (n == null || !n.isLeaf) return;
    n.value = values;
    _push(n, values);
  }

  /// A signal or an action's message: sent to the listeners, kept nowhere.
  void fire(String path, List<Object?> values) {
    final n = find(path);
    if (n == null) return;
    _push(n, values);
  }

  void _push(ServerNode n, List<Object?> values) {
    if (_clients.isEmpty) return;
    final packet = _message(n, values).encode();
    for (final c in _clients) {
      if (c.listening.contains(n.path)) {
        try {
          c.socket.add(packet);
        } on Object {
          // the client went
        }
      }
    }
  }

  OscMessage _message(ServerNode n, List<Object?> values) {
    final tags = OscMessage.tagsOf(n.type);
    final types = StringBuffer();
    final args = <Object?>[];
    for (var k = 0; k < tags.length; k++) {
      final v = k < values.length ? values[k] : null;
      final t = tags[k];
      if (t == 'T' || t == 'F') {
        final on = v is bool ? v : (v is num && v != 0);
        types.write(on ? 'T' : 'F');
        args.add(on);
      } else {
        types.write(t);
        args.add(v);
      }
    }
    return OscMessage(n.path, types.toString(), args);
  }

  void _structureChanged() {
    if (_clients.isEmpty) return;
    _structure?.cancel();
    _structure = Timer(const Duration(milliseconds: 50), () {
      for (final c in _clients) {
        try {
          c.socket.add(jsonEncode({'COMMAND': 'PATH_CHANGED', 'DATA': '/'}));
        } on Object {
          // gone
        }
      }
    });
  }

  // ---- messages that come in

  void _apply(OscMessage m) {
    final n = find(m.address);
    if (n == null || !n.isLeaf || n.access & 2 == 0) return;
    final values = <Object?>[for (final a in m.args) a is Uint8List ? null : a];
    if (n.access & 1 != 0 && n.type != 'N') n.value = values;
    n.onSet?.call(values);
    onRemoteSet?.call(n.path, values);
    if (n.access & 1 != 0) _push(n, values);
  }

  // ---- serving

  Future<void> start({
    int httpPort = 0,
    int oscPort = 0,
    InternetAddress? address,
  }) async {
    final bindTo = address ?? InternetAddress.anyIPv4;
    _http = await HttpServer.bind(bindTo, httpPort, shared: false);
    _http!.listen(_request, onError: (Object _) {});
    _udp = await RawDatagramSocket.bind(bindTo, oscPort);
    _udp!.listen((e) {
      if (e != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = _udp!.receive()) != null) {
        for (final m in OscMessage.decode(d!.data)) {
          _apply(m);
        }
      }
    });
  }

  Future<void> stop() async {
    _structure?.cancel();
    for (final c in List.of(_clients)) {
      await c.socket.close();
    }
    _clients.clear();
    await _http?.close(force: true);
    _udp?.close();
    _http = null;
    _udp = null;
  }

  Json hostInfo() => {
    'NAME': name,
    'EXTENSIONS': {
      'ACCESS': true,
      'CLIPMODE': false,
      'RANGE': true,
      'TYPE': true,
      'VALUE': true,
      'DESCRIPTION': true,
      'LISTEN': true,
      'PATH_CHANGED': true,
    },
    'OSC_PORT': oscPort,
    'OSC_TRANSPORT': 'UDP',
    'WS_PORT': httpPort,
  };

  Future<void> _request(HttpRequest req) async {
    try {
      if (WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        final client = _WsClient(ws);
        _clients.add(client);
        ws.listen(
          (data) {
            if (data is String) {
              final o = mapOf(jsonDecode(data));
              final path = strOf(o['DATA']);
              switch (strOf(o['COMMAND'])) {
                case 'LISTEN':
                  client.listening.add(path);
                case 'IGNORE':
                  client.listening.remove(path);
              }
            } else if (data is List<int>) {
              for (final m in OscMessage.decode(
                data is Uint8List ? data : Uint8List.fromList(data),
              )) {
                _apply(m);
              }
            }
          },
          onDone: () => _clients.remove(client),
          onError: (Object _) => _clients.remove(client),
        );
        return;
      }
      final res = req.response;
      res.headers
        ..set('Access-Control-Allow-Origin', '*')
        ..contentType = ContentType.json;
      final query = req.uri.query;
      final path = req.uri.path.isEmpty ? '/' : req.uri.path;
      if (query == 'HOST_INFO') {
        res.write(jsonEncode(hostInfo()));
      } else {
        final n = find(path);
        if (n == null) {
          res.statusCode = HttpStatus.notFound;
        } else if (query.isEmpty) {
          res.write(jsonEncode(n.toJson()));
        } else {
          final j = n.toJson();
          final a = query.toUpperCase();
          if (a == 'VALUE' &&
              !(n.isLeaf && n.access & 1 != 0 && n.value.isNotEmpty)) {
            res.statusCode = HttpStatus.noContent;
          } else {
            res.write(
              jsonEncode(j.containsKey(a) ? {a: j[a]} : <String, dynamic>{}),
            );
          }
        }
      }
      await res.close();
    } on Object {
      try {
        await req.response.close();
      } on Object {
        // gone
      }
    }
  }
}
