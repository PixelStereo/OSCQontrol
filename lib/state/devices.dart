// The devices Kadran talks to: OSCQuery ones (found on the network or typed in, a client each) and plain OSC ones
// (an address and a UDP port; the addresses they take are declared by hand).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../core/osc.dart';
import '../core/tree.dart';
import '../net/discovery.dart';
import '../net/oscquery_client.dart';
import '../net/udp.dart';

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
  OscQueryClient? client;
  final List<OscPoint> points = [];
  final RemoteTree local =
      RemoteTree(); // OSC: what the points make, and the values sent
  InternetAddress? address;
  int treeRevision = 0;

  RemoteTree get tree =>
      kind == DeviceKind.query ? (client?.tree ?? local) : local;

  DeviceState get state {
    if (kind == DeviceKind.osc) {
      return address != null ? DeviceState.ready : DeviceState.connecting;
    }
    return switch (client?.state ?? ClientState.idle) {
      ClientState.idle => DeviceState.idle,
      ClientState.connecting => DeviceState.connecting,
      ClientState.ready => DeviceState.ready,
      ClientState.failed => DeviceState.failed,
    };
  }

  bool get ready => state == DeviceState.ready;

  String get failure => client?.failure ?? '';

  String get where => '$host:$port';

  /// The namespace of a plain OSC device, from its points.
  void rebuild() {
    final root = RemoteNode('')..path = '/';
    for (final p in points) {
      var n = root;
      var path = '';
      for (final part in p.path.split('/').where((s) => s.isNotEmpty)) {
        path += '/$part';
        n = n.children.putIfAbsent(part, () => RemoteNode(part)..path = path);
      }
      n.type = p.type;
      n.access = p.type == 'N' ? 2 : 3;
      if (p.type == 'N') n.kind = 'action';
      if (p.type == 'f' || p.type == 'i') {
        n.range = [
          {'MIN': p.min, 'MAX': p.max},
        ];
      }
      if (n.value.isEmpty && p.type != 'N') {
        n.value = [p.type == 'T' ? false : (p.type == 's' ? '' : p.min)];
      }
    }
    // the values already sent are kept
    for (final leaf in local.leaves()) {
      final again = root.children.isEmpty ? null : _find(root, leaf.path);
      if (again != null && leaf.value.isNotEmpty && again.type == leaf.type) {
        again.value = leaf.value;
      }
    }
    local
      ..root = root
      ..loaded = true;
    treeRevision++;
  }

  static RemoteNode? _find(RemoteNode root, String path) {
    var n = root;
    for (final part in path.split('/').where((s) => s.isNotEmpty)) {
      final c = n.children[part];
      if (c == null) return null;
      n = c;
    }
    return n;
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
    _discovery = NetDiscovery(onFound: _found, onLost: _lost);
    _retry = Timer.periodic(const Duration(seconds: 4), (_) => _retryFailed());
  }

  final List<Device> devices = [];
  final Map<String, FoundService> nearby =
      {}; // plain OSC services of the network, by key
  late final NetDiscovery _discovery;
  late final Timer _retry;
  int _nextId = 1;

  /// A value of a parameter changed (a device pushed it, or it was written here).
  void Function(int scope, String path)? onValue;

  /// A device's namespace changed (it was read, or it changed).
  void Function(int scope)? onTree;

  /// Asked before a device that went away is dropped: is a control still showing it?
  bool Function(int id)? referenced;

  /// What a device of the network is called to be found again: its own name, or where it is.
  bool Function(FoundService s)? isSelf;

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

  void _found(FoundService s) {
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

  void _lost(FoundService s) {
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
    d.address = await resolveHost(d.host);
    notifyListeners();
  }

  void open(int id) {
    final d = device(id);
    if (d == null || d.kind != DeviceKind.query) return;
    d.client?.close();
    final c = OscQueryClient(
      onReady: () {
        d.treeRevision++;
        notifyListeners();
        onTree?.call(d.id);
      },
      onFailed: (_) => notifyListeners(),
      onTreeChanged: () {
        d.treeRevision++;
        notifyListeners();
        onTree?.call(d.id);
      },
      onValue: (path, value) => onValue?.call(d.id, path),
    );
    d.client = c;
    notifyListeners();
    unawaited(c.open(d.host, d.port));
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
    d.client?.listen(path);
  }

  void ignore(int scope, String path) {
    final d = device(scope);
    if (d == null || d.kind != DeviceKind.query) return;
    d.client?.ignore(path);
  }

  /// Writes the values of a parameter (one per argument). false: not sent.
  bool write(int scope, String path, List<dynamic> values) {
    final d = device(scope);
    if (d == null) return false;
    if (d.kind == DeviceKind.query) {
      final c = d.client;
      if (c == null) return false;
      final ok = c.write(path, values);
      if (ok) onValue?.call(scope, path);
      return ok;
    }
    final n = d.local.find(path);
    final addr = d.address;
    if (n == null || addr == null) return false;
    final ok = UdpSender.shared.sendMessage(
      OscQueryClient.toMessage(n, values),
      addr,
      d.port,
    );
    if (n.type != 'N') n.value = values;
    onValue?.call(scope, path);
    return ok;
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
    return n == null ? null : OscQueryClient.toMessage(n, values);
  }
}
