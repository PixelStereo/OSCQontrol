// The devices OSCQontrol talks to: OSCQuery ones (found on the network or typed in, a client each) and plain OSC ones
// (an address and a UDP port; the addresses they take are declared by hand).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pxs_flutter/pxs_flutter.dart'
    show
        OscMessage,
        PxsClientState,
        PxsDiscovery,
        PxsFoundService,
        PxsOscQueryClient,
        PxsUdpSender,
        pxsResolveHost;

import '../core/json.dart';
import '../core/tree.dart';

enum DeviceKind { query, osc }

enum DeviceState { idle, connecting, ready, failed }

/// An address a plain OSC device takes: f (float), i (integer), T (on/off), s (text) or N (a trigger).
class OscPoint {
  OscPoint({required this.path, this.type = 'f', this.min = 0, this.max = 1});

  String path;
  String type;
  double min, max;

  Json toJson() => {'path': path, 'type': type, 'min': min, 'max': max};

  static OscPoint fromJson(Json o) => OscPoint(
    path: strOf(o['path']),
    type: strOf(o['type'], 'f'),
    min: numOf(o['min'], 0),
    max: numOf(o['max'], 1),
  );
}

class Device {
  Device({
    required this.id,
    required this.kind,
    required this.name,
    required this.host,
    required this.port,
  });

  final int id;
  final DeviceKind kind;
  String name, host;
  int port; // OSCQuery: the HTTP port; OSC: the UDP port
  bool manual = false; // typed in by the operator: kept between launches even when nothing uses it
  bool online = false; // announced on the network, or typed in and reachable
  PxsOscQueryClient? client;
  final List<OscPoint> points = [];

  /// The addresses heard, under the address the device knows ("/x" for "/x#2").
  final Map<String, Set<String>> heard = {};

  /// The values last sent to a message of several: what a write-only one holds.
  final Map<String, List<dynamic>> written = {};

  /// How many messages with no value came, by address: a signal's lamp flashes when it changes.
  final Map<String, int> received = {};
  final RemoteTree local =
      RemoteTree(); // OSC: what the points make, and the values sent
  InternetAddress? address;
  int treeRevision = 0;

  RemoteTree? _view;
  PxsOscQueryClient? _viewOf;

  /// What the device says of itself: its client's tree (pxs-core's), or what the points of a plain OSC device make.
  RemoteTree get tree {
    final c = client;
    if (kind != DeviceKind.query || c == null) return local;
    if (_viewOf != c) {
      _viewOf = c;
      _view = RemoteTree(c.tree);
    }
    return _view!;
  }

  DeviceState get state {
    if (kind == DeviceKind.osc) {
      return address != null ? DeviceState.ready : DeviceState.connecting;
    }
    return switch (client?.state ?? PxsClientState.idle) {
      PxsClientState.idle => DeviceState.idle,
      PxsClientState.connecting => DeviceState.connecting,
      PxsClientState.ready => DeviceState.ready,
      PxsClientState.failed => DeviceState.failed,
    };
  }

  bool get ready => state == DeviceState.ready;

  String get failure => client?.failure ?? '';

  String get where => '$host:$port';

  /// The namespace of a plain OSC device, from its points: what a device would answer to GET /, read by pxs-core like any other.
  void rebuild() {
    final kept = <String, List<dynamic>>{}; // the values already sent are kept
    final types = <String, String>{};
    for (final leaf in local.leaves()) {
      kept[leaf.path] = leaf.value;
      types[leaf.path] = leaf.type;
    }
    final root = <String, dynamic>{
      'FULL_PATH': '/',
      'ACCESS': 0,
      'CONTENTS': <String, dynamic>{},
    };
    for (final p in points) {
      var n = root;
      var path = '';
      for (final part in p.path.split('/').where((s) => s.isNotEmpty)) {
        path += '/$part';
        final contents = n['CONTENTS'] as Map<String, dynamic>;
        n = contents.putIfAbsent(
          part,
          () => <String, dynamic>{
            'FULL_PATH': path,
            'ACCESS': 0,
            'CONTENTS': <String, dynamic>{},
          },
        ) as Map<String, dynamic>;
      }
      n
        ..['TYPE'] = p.type
        ..['ACCESS'] = p.type == 'N' ? 2 : 3;
      if (p.type == 'f' || p.type == 'i') {
        n['RANGE'] = [
          {'MIN': p.min, 'MAX': p.max},
        ];
      }
      if (p.type != 'N') {
        final old = kept[p.path];
        n['VALUE'] = old != null && old.isNotEmpty && types[p.path] == p.type
            ? old
            : [p.type == 'T' ? false : (p.type == 's' ? '' : p.min)];
      }
      if ((n['CONTENTS'] as Map).isEmpty) n.remove('CONTENTS');
    }
    local.loadText(jsonEncode(root));
    treeRevision++;
  }

  Json toJson({bool withPoints = true}) {
    final o = <String, dynamic>{
      'id': '$id',
      'name': name,
      'host': host,
      'port': port,
    };
    if (kind == DeviceKind.osc) {
      o['kind'] = 'osc';
      if (withPoints) o['points'] = [for (final p in points) p.toJson()];
    }
    return o;
  }
}

/// The list of devices, their state and their values. Tells what changed: the list, a namespace, a value.
class DeviceManager extends ChangeNotifier {
  DeviceManager() {
    _discovery = PxsDiscovery(onFound: _found, onLost: _lost);
    _retry = Timer.periodic(const Duration(seconds: 4), (_) => _retryFailed());
  }

  final List<Device> devices = [];
  final Map<String, PxsFoundService> nearby =
      {}; // plain OSC services of the network, by key
  late final PxsDiscovery _discovery;
  late final Timer _retry;
  int _nextId = 1;

  /// A value of a parameter changed (a device pushed it, or it was written here).
  void Function(int scope, String path)? onValue;

  /// A device's namespace changed (it was read, or it changed).
  void Function(int scope)? onTree;

  /// Asked before a device that went away is dropped: is a control still showing it?
  bool Function(int id)? referenced;

  /// What a device of the network is called to be found again: its own name, or where it is.
  bool Function(PxsFoundService s)? isSelf;

  Device? device(int id) {
    for (final d in devices) {
      if (d.id == id) return d;
    }
    return null;
  }

  Future<void> startSearch() => _discovery.start();

  Future<void> rescan() async {
    nearby.removeWhere((k, v) => !v.oscQuery);
    await _discovery.restart();
    // a connection may have died while the app was away: the ones that are not up are tried again, the others refreshed
    for (final d in devices) {
      if (d.kind != DeviceKind.query) continue;
      if (d.state == DeviceState.ready) {
        unawaited(d.client?.refresh());
      } else {
        open(d.id);
      }
    }
    notifyListeners();
  }

  // ---- the network

  void _found(PxsFoundService s) {
    if (isSelf?.call(s) ?? false) return;
    if (s.oscQuery) {
      final d = _byName(s.name) ?? _byHost(s.host, s.port);
      if (d != null) {
        final moved = d.host != s.host || d.port != s.port;
        d.online = true;
        if (moved) {
          d
            ..host = s.host
            ..port = s.port;
          open(d.id);
        } else if (d.state == DeviceState.failed ||
            d.state == DeviceState.idle) {
          open(d.id);
        }
        notifyListeners();
        return;
      }
      final id = addDevice(s.name, s.host, s.port);
      device(id)?.online = true;
      open(id);
    } else {
      nearby[s.key] = s;
      notifyListeners();
    }
  }

  void _lost(PxsFoundService s) {
    if (s.oscQuery) {
      final d = _byName(s.name);
      if (d != null && d.kind == DeviceKind.query) {
        d.online = false;
        pruneDevices();
        notifyListeners();
      }
    } else {
      nearby.remove(s.key);
      notifyListeners();
    }
  }

  Device? _byName(String name) {
    for (final d in devices) {
      if (d.kind == DeviceKind.query && d.name == name) return d;
    }
    return null;
  }

  Device? _byHost(String host, int port) {
    for (final d in devices) {
      if (d.kind == DeviceKind.query && d.host == host && d.port == port) {
        return d;
      }
    }
    return null;
  }

  /// Offline devices nothing shows any more go (a plain OSC device is kept until it is removed).
  void pruneDevices() {
    final gone = [
      for (final d in devices)
        if (d.kind == DeviceKind.query &&
            !d.online &&
            d.state != DeviceState.ready &&
            !(referenced?.call(d.id) ?? false))
          d,
    ];
    for (final d in gone) {
      d.client?.close();
      devices.remove(d);
    }
    if (gone.isNotEmpty) notifyListeners();
  }

  // ---- adding and removing

  /// The same one again gives the one known.
  int addDevice(String name, String host, int port) {
    final known = _byHost(host, port);
    if (known != null) return known.id;
    final d = Device(
      id: _nextId++,
      kind: DeviceKind.query,
      name: name,
      host: host,
      port: port,
    );
    devices.add(d);
    notifyListeners();
    return d.id;
  }

  int addOscDevice(String name, String host, int port) {
    for (final d in devices) {
      if (d.kind == DeviceKind.osc && d.host == host && d.port == port) {
        return d.id;
      }
    }
    final d = Device(
      id: _nextId++,
      kind: DeviceKind.osc,
      name: name,
      host: host,
      port: port,
    );
    devices.add(d);
    d.rebuild();
    unawaited(_resolveOsc(d));
    notifyListeners();
    return d.id;
  }

  /// A device as a document names it: the id is the document's, this gives the one here.
  int adopt(Json o) {
    final name = strOf(o['name']);
    final port = intOf(o['port'], 0);
    final host = strOf(o['host']);
    if (name.isEmpty) return 0;
    if (strOf(o['kind']) == 'osc') {
      final id = addOscDevice(name, host, port);
      final d = device(id);
      if (d != null) {
        for (final pv in listOf(o['points'])) {
          final p = OscPoint.fromJson(mapOf(pv));
          if (p.path.startsWith('/')) addPoint(id, p);
        }
      }
      return id;
    }
    final d = _byName(name);
    return d?.id ?? addDevice(name, host, port);
  }

  Future<void> _resolveOsc(Device d) async {
    d.address = await pxsResolveHost(d.host);
    unawaited(PxsUdpSender.shared.ensure());
    notifyListeners();
  }

  void open(int id) {
    final d = device(id);
    if (d == null || d.kind != DeviceKind.query) return;
    d.client?.close();
    final c = PxsOscQueryClient(
      onReady: () {
        d.treeRevision++;
        d.tree.forget();
        notifyListeners();
        onTree?.call(d.id);
        unawaited(_describe(d));
      },
      onFailed: (_) => notifyListeners(),
      onTreeChanged: () {
        d.treeRevision++;
        d.tree.forget();
        notifyListeners();
        onTree?.call(d.id);
        unawaited(_describe(d));
      },
      onValue: (path, value) => _pushed(d, path),
    );
    d.client = c;
    notifyListeners();
    unawaited(c.open(d.host, d.port));
  }

  void _pushed(Device d, String path) {
    final n = d.tree.find(path);
    if (n != null && (n.type == 'N' || n.type == 'I')) {
      d.received[path] = (d.received[path] ?? 0) + 1;
    }
    _tell(d, path);
  }

  /// The value at [path] changed, and so did what is heard of its values.
  void _tell(Device d, String path) {
    onValue?.call(d.id, path);
    for (final p in d.heard[path] ?? const <String>{}) {
      if (p != path) onValue?.call(d.id, p);
    }
  }

  /// The messages of several values are asked for their ranges and units.
  Future<void> _describe(Device d) async {
    final c = d.client;
    if (c == null) return;
    final paths = [
      for (final n in d.tree.leaves())
        if (n.isMulti) n.path,
    ].take(200).toList();
    if (paths.isEmpty) return;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    var any = false;
    try {
      for (final path in paths) {
        final request = await http
            .getUrl(
              Uri(
                scheme: 'http',
                host: c.address?.address ?? d.host,
                port: d.port,
                path: path,
              ),
            )
            .timeout(const Duration(seconds: 5));
        final reply = await request.close().timeout(const Duration(seconds: 5));
        if (reply.statusCode != 200) {
          await reply.drain<void>();
          continue;
        }
        final text = await utf8
            .decodeStream(reply)
            .timeout(const Duration(seconds: 5));
        if (d.client != c || text.length > 1 << 20) break;
        d.tree.describe(path, mapOf(jsonDecode(text)));
        any = true;
      }
    } on Object {
      // without them a value is 0 to 1
    } finally {
      http.close(force: true);
    }
    if (any && d.client == c) {
      d.treeRevision++;
      notifyListeners();
      onTree?.call(d.id);
    }
  }

  void _retryFailed() {
    var any = false;
    for (final d in devices) {
      if (d.kind == DeviceKind.query &&
          d.state == DeviceState.failed &&
          (referenced?.call(d.id) ?? false)) {
        open(d.id);
        any = true;
      }
    }
    if (any) notifyListeners();
  }

  void rename(int id, String name) {
    final d = device(id);
    if (d == null || name.trim().isEmpty) return;
    d.name = name.trim();
    notifyListeners();
  }

  /// false: a control still shows it (or no such device).
  bool remove(int id) {
    final d = device(id);
    if (d == null || (referenced?.call(id) ?? false)) return false;
    d.client?.close();
    devices.remove(d);
    notifyListeners();
    return true;
  }

  bool addPoint(int id, OscPoint p) {
    final d = device(id);
    if (d == null || d.kind != DeviceKind.osc) return false;
    final path = p.path.trim();
    if (!path.startsWith('/') ||
        path.length >= 200 ||
        path.contains(RegExp(r'[\s#*,?\[\]{}]'))) {
      return false;
    }
    if (!const ['f', 'i', 'T', 's', 'N'].contains(p.type)) return false;
    if (d.points.any((q) => q.path == path)) return false;
    d.points.add(
      OscPoint(
        path: path,
        type: p.type,
        min: p.min,
        max: p.max > p.min ? p.max : p.min + 1,
      ),
    );
    d.rebuild();
    notifyListeners();
    onTree?.call(id);
    return true;
  }

  /// false: no such number, or the maximum is not above the minimum.
  bool setPointRange(int id, String path, double min, double max) {
    final d = device(id);
    if (d == null || d.kind != DeviceKind.osc || !(max > min)) return false;
    for (final p in d.points) {
      if (p.path != path || (p.type != 'f' && p.type != 'i')) continue;
      p
        ..min = min
        ..max = max;
      d.rebuild();
      notifyListeners();
      onTree?.call(id);
      return true;
    }
    return false;
  }

  bool removePoint(int id, String path, {bool Function(int, String)? used}) {
    final d = device(id);
    if (d == null || d.kind != DeviceKind.osc) return false;
    if (used?.call(id, path) ?? false) return false;
    final before = d.points.length;
    d.points.removeWhere((p) => p.path == path);
    if (d.points.length == before) return false;
    d.rebuild();
    notifyListeners();
    onTree?.call(id);
    return true;
  }

  // ---- parameters

  RemoteNode? node(int scope, String path) => device(scope)?.tree.find(path);

  ParamInfo? info(int scope, String path) => node(scope, path)?.toParamInfo();

  /// The value now, as the device gave it (a list: one entry per argument); empty when unknown.
  List<dynamic> value(int scope, String path) =>
      node(scope, path)?.value ?? const [];

  /// Hears the changes of this address.
  void listen(int scope, String path) {
    final d = device(scope);
    if (d == null || d.kind != DeviceKind.query) return;
    final base = RemoteNode.basePath(path);
    (d.heard[base] ??= {}).add(path);
    d.client?.listen(base);
  }

  void ignore(int scope, String path) {
    final d = device(scope);
    if (d == null || d.kind != DeviceKind.query) return;
    final base = RemoteNode.basePath(path);
    final others = d.heard[base]?..remove(path);
    if (others != null && others.isNotEmpty) return;
    d.heard.remove(base);
    d.client?.ignore(base);
  }

  /// Writes the values of a parameter (one per argument). false: not sent.
  bool write(int scope, String path, List<dynamic> values) {
    final d = device(scope);
    if (d == null) return false;
    if (d.kind == DeviceKind.query) {
      final c = d.client;
      if (c == null) return false;
      final base = RemoteNode.basePath(path);
      final n = d.tree.find(base);
      // An action with no TYPE (Millumin's launchNextColumn): pxs-flutter's client does not send a node with no TYPE, so
      // the message is sent here, as OSC with no argument
      if (n != null &&
          n.type.isEmpty &&
          n.access & 2 != 0 &&
          n.children.isEmpty) {
        final addr = c.address;
        if (c.state != PxsClientState.ready || addr == null || c.oscPort == 0) {
          return false;
        }
        return PxsUdpSender.shared.sendMessage(
          n.path,
          '',
          const [],
          addr,
          c.oscPort,
        );
      }
      var out = values;
      if (n != null && n.isMulti) {
        final whole = _whole(d, n, RemoteNode.argOf(path), values);
        if (whole == null) return false;
        out = whole;
      } else if (base != path) {
        return false;
      }
      final ok = c.write(base, out);
      if (ok) {
        if (n != null && n.isMulti) d.written[base] = out;
        _tell(d, base);
      }
      return ok;
    }
    final n = d.local.find(path);
    final addr = d.address;
    if (n == null || addr == null) return false;
    final m = PxsOscQueryClient.message(n.type, values);
    if (m == null) return false;
    final ok = PxsUdpSender.shared.sendMessage(
      n.path,
      m.types,
      m.args,
      addr,
      d.port,
    );
    if (n.type != 'N') d.local.setValue(path, values);
    onValue?.call(scope, path);
    return ok;
  }

  /// All the values of a message of several: one of them changed ([arg]), the others as they are (or as last sent, or
  /// their defaults, or nothing: 0, "", off); or the whole of it typed as words.
  List<dynamic>? _whole(Device d, RemoteNode n, int arg, List<dynamic> values) {
    final tags = n.tags;
    if (arg == 0) {
      final one = values.length == 1 ? values.first : null;
      return one is String ? RemoteNode.valuesOfWords(tags, one) : values;
    }
    if (arg < 1 || arg > tags.length || values.length != 1) return null;
    return _mergeParts(d, n, {arg: values.first});
  }

  /// Send all changed components of one OSC message in a single write.
  bool writeParts(int scope, String base, Map<int, dynamic> changes) {
    final d = device(scope);
    if (d == null || d.kind != DeviceKind.query) return false;
    final n = d.tree.find(base);
    if (n == null || !n.isMulti || changes.isEmpty) return false;
    final count = n.tags.length;
    if (changes.keys.any((i) => i < 1 || i > count)) return false;
    return write(scope, base, _mergeParts(d, n, changes));
  }

  List<dynamic> _mergeParts(Device d, RemoteNode n, Map<int, dynamic> changes) {
    final tags = n.tags;
    final sent = d.written[n.path], def = n.defaultValue;
    // a message that cannot be read never changes in the tree: what was last sent is the truth
    final now = n.access & 1 == 0 ? sent ?? n.value : n.value;
    Object? at(List<dynamic>? list, int i) =>
        list != null && i < list.length ? list[i] : null;
    return [
      for (var i = 0; i < tags.length; i++)
        if (changes.containsKey(i + 1))
          changes[i + 1]
        else
          at(now, i) ??
              at(sent, i) ??
              at(def, i) ??
              switch (tags[i]) {
                's' || 'S' => '',
                'T' || 'F' => false,
                'N' || 'I' => null,
                _ => 0,
              },
    ];
  }

  /// Sets a parameter from a number, as its type takes it (a switch from 0.5, a choice by index, a trigger fired from 0.5).
  bool setNumber(int scope, String path, double v) {
    final info = this.info(scope, path);
    if (info == null || !info.canWrite) return false;
    switch (info.type) {
      case ParamType.float:
        return write(scope, path, [v]);
      case ParamType.int:
        return write(scope, path, [v.round()]);
      case ParamType.bool:
        return write(scope, path, [v >= 0.5]);
      case ParamType.choice:
        final i = v.round();
        return i >= 0 &&
            i < info.choices.length &&
            write(scope, path, [info.choices[i]]);
      case ParamType.trigger:
        return v >= 0.5 && write(scope, path, const [null]);
      case ParamType.text:
        return false;
    }
  }

  /// The value as a number (a switch 0 or 1, a choice its index); null when there is none.
  double? number(int scope, String path) {
    final info = this.info(scope, path);
    final v = value(scope, path);
    if (info == null || v.isEmpty) return null;
    final x = v[0];
    switch (info.type) {
      case ParamType.float:
      case ParamType.int:
        return x is num ? x.toDouble() : null;
      case ParamType.bool:
        return x is bool ? (x ? 1 : 0) : (x is num ? (x != 0 ? 1 : 0) : null);
      case ParamType.choice:
        final i = info.choices.indexOf('$x');
        return i >= 0 ? i.toDouble() : null;
      case ParamType.trigger:
      case ParamType.text:
        return null;
    }
  }

  Future<void> shutdown() async {
    _retry.cancel();
    await _discovery.stop();
    for (final d in devices) {
      d.client?.close();
    }
  }

  OscMessage? debugMessage(int scope, String path, List<dynamic> values) {
    final n = node(scope, path);
    final m = n == null ? null : PxsOscQueryClient.message(n.type, values);
    return n == null || m == null ? null : OscMessage(n.path, m.types, m.args);
  }
}
