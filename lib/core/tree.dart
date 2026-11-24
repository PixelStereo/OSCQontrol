// What an OSCQuery device says about itself: its namespace (nodes, types, ranges, values), and for each parameter what a
// control can make of it (ParamInfo). The tree is pxs-core's (PxsRemoteTree): what a node is (a value, a container, both),
// what a parameter's range and default are, is decided there, once, for every application. This is the view the interface reads it by.
import 'dart:convert';

import 'package:pxs_flutter/pxs_flutter.dart'
    show PxsRemoteNode, PxsRemoteParam, PxsRemoteTree;

import 'json.dart';

enum ParamType { float, int, bool, choice, text, trigger }

/// A parameter as a control sees it.
class ParamInfo {
  ParamInfo({
    required this.path,
    required this.label,
    required this.type,
    this.canRead = true,
    this.canWrite = true,
    this.signal = false,
    this.min = 0,
    this.max = 1,
    this.step = 0.01,
    this.unbounded = false,
    this.choices = const [],
    this.unit = '',
    this.defaultValue,
  });

  final String path;
  final String label;
  final ParamType type;
  final bool canRead, canWrite;
  final bool signal; // emitted by the device, never set
  final double min, max, step;
  final bool unbounded;
  final List<String> choices;
  final String unit;
  final Object? defaultValue;

  bool get isNumber => type == ParamType.float || type == ParamType.int;
}

/// A node of a device's tree: a view of pxs-core's, read when first asked (the data is not copied for every node of a big tree).
class RemoteNode {
  RemoteNode._(this._tree, this.path);

  final RemoteTree _tree;
  final String path;
  PxsRemoteNode? _node;
  bool _read = false;

  PxsRemoteNode? get _data {
    if (!_read) {
      _read = true;
      _node = _tree.native.node(path);
    }
    return _node;
  }

  String get name => _data?.name ?? '';
  String get type => _data?.type ?? '';
  String get description => _data?.description ?? '';
  int get access => _data?.access ?? 0; // 1 read, 2 write, 3 both
  String get kind =>
      _data?.kind ??
      ''; // 'action', 'signal' or '' (a parameter or a container)
  List<dynamic> get value => _data?.value ?? const [];
  List<dynamic> get defaultValue => _data?.defaultValue ?? const [];

  /// A parameter: a node with a value, whether it holds other nodes too or not (a value and its enable switch, a color and its r, g, b).
  /// pxs-core decides it.
  bool get isParam => _data?.hasValue ?? false;

  /// It holds other nodes.
  bool get isContainer => (_data?.children ?? const []).isNotEmpty;

  /// The nodes it holds, by their names.
  Map<String, RemoteNode> get children {
    final names = _data?.children ?? const <String>[];
    return {
      for (final n in names)
        n: RemoteNode._(_tree, path == '/' ? '/$n' : '$path/$n'),
    };
  }

  /// A parameter a control can show (a one-argument type); null for the rest.
  ParamInfo? toParamInfo() {
    final p = _data?.param;
    if (p == null) return null;
    return _info(p, access);
  }

  ParamInfo _info(PxsRemoteParam p, int acc) {
    final type = switch (p.type) {
      'float' => ParamType.float,
      'int' => ParamType.int,
      'bool' => ParamType.bool,
      'choice' => ParamType.choice,
      'text' => ParamType.text,
      _ => ParamType.trigger,
    };
    if (type == ParamType.trigger) {
      return ParamInfo(
        path: path,
        label: p.label,
        type: type,
        canRead: false,
        canWrite: true,
      );
    }
    return ParamInfo(
      path: path,
      label: p.label,
      type: type,
      canRead: p.access & 1 != 0,
      canWrite: p.access & 2 != 0,
      signal: p.signal,
      min: p.min,
      max: p.max,
      step: p.step,
      unbounded: p.unbounded,
      choices: p.choices,
      unit: p.unit,
      defaultValue: p.defaultValue,
    );
  }
}

/// A device's tree: pxs-core's remote tree, read through [RemoteNode]s. Needs the pxs-core library open (`Pxs.open`).
class RemoteTree {
  /// A new tree, or a view of one that something else keeps up to date (a client's).
  RemoteTree([PxsRemoteTree? native])
    : native = native ?? PxsRemoteTree(),
      _owns = native == null;

  final PxsRemoteTree native;
  final bool _owns;
  bool loaded = false;

  void clear() {
    native.clear();
    loaded = false;
  }

  /// Replaces everything with a device's answer to GET /. false when it is not a node.
  bool load(Json json) => loadText(jsonEncode(json));

  bool loadText(String text) {
    if (!native.load(text)) return false;
    loaded = true;
    return true;
  }

  RemoteNode get root => RemoteNode._(this, '/');

  RemoteNode? find(String path) {
    final n = RemoteNode._(this, path.isEmpty ? '/' : path);
    return n._data == null ? null : n;
  }

  bool setValue(String path, List<dynamic> value) =>
      native.setValue(path, value);

  /// Changes when the namespace changes (not when a value does).
  String get signature => native.signature();

  /// Every parameter under [from] (the whole tree by default), in order.
  List<RemoteNode> leaves([RemoteNode? from]) {
    final prefix = from == null || from.path == '/' ? null : from.path;
    return [
      for (final p in native.leaves())
        if (prefix == null || p == prefix || p.startsWith('$prefix/'))
          RemoteNode._(this, p),
    ];
  }

  /// Frees the native tree it made (not one it is a view of).
  void dispose() {
    if (_owns) native.dispose();
  }
}

class OscTypeCount {
  /// The arguments of a type tag string (the brackets of an array not counted).
  static int of(String type) =>
      type.split('').where((c) => c != '[' && c != ']').length;
}
