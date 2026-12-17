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
  /// [path] with "#k": the k-th value of a message of several.
  RemoteNode._(this._tree, this.path) : arg = argOf(path);

  final RemoteTree _tree;
  final String path;

  /// 0: the node itself; else which of its values this is (from 1).
  final int arg;
  PxsRemoteNode? _node;
  bool _read = false;

  /// "#" is never in an OSC address.
  static String basePath(String path) {
    final h = path.indexOf('#');
    return h < 0 ? path : path.substring(0, h);
  }

  static int argOf(String path) {
    final h = path.indexOf('#');
    return h < 0 ? 0 : int.tryParse(path.substring(h + 1)) ?? -1;
  }

  PxsRemoteNode? get _data {
    if (!_read) {
      _read = true;
      final n = _tree.native.node(basePath(path));
      final k = arg;
      _node = k == 0 || (n != null && k > 0 && k <= _tags(n.type).length)
          ? n
          : null;
    }
    return _node;
  }

  static List<String> _tags(String type) => [
    for (final c in type.split(''))
      if (c != '[' && c != ']') c,
  ];

  /// The type tags of its values, one each.
  List<String> get tags => _tags(type);

  /// A message of several values: it is words as a whole, and each value is a parameter of its own.
  bool get isMulti => arg == 0 && _tags(_data?.type ?? '').length > 1;

  bool get exists => _data != null;
  String get name => arg == 0 ? _data?.name ?? '' : '#$arg';
  String get type {
    final t = _data?.type ?? '';
    return arg == 0 || _data == null ? t : _tags(t)[arg - 1];
  }

  String get description => arg == 0 ? _data?.description ?? '' : '';
  int get access => _data?.access ?? 0; // 1 read, 2 write, 3 both
  String get kind =>
      _data?.kind ??
      ''; // 'action', 'signal' or '' (a parameter or a container)
  List<dynamic> get value => _one(_data?.value ?? const []);
  List<dynamic> get defaultValue => _one(_data?.defaultValue ?? const []);

  List<dynamic> _one(List<dynamic> all) => arg == 0
      ? all
      : (arg <= all.length && all[arg - 1] != null ? [all[arg - 1]] : const []);

  /// What a message of several values holds, as words ("0.5 0.25 3"); a word with a space is quoted.
  String get words => [
    for (final v in _data?.value ?? const <dynamic>[])
      if (v is String)
        v.isEmpty || v.contains(' ') ? '"$v"' : v
      else if (v is double && v == v.roundToDouble() && v.abs() < 1e15)
        '${v.round()}'
      else if (v != null)
        '$v',
  ].join(' ');

  /// What is typed for such a message: one word for each of its values (none for N and I). null: not enough words, or
  /// not a number where one is due.
  static List<Object?>? valuesOfWords(List<String> tags, String text) {
    final words = [
      for (final m in RegExp(r'"([^"]*)"?|(\S+)').allMatches(text))
        m.group(1) ?? m.group(2)!,
    ];
    final out = <Object?>[];
    var w = 0;
    for (final tag in tags) {
      if (tag == 'N' || tag == 'I') {
        out.add(null);
        continue;
      }
      if (w >= words.length) return null;
      final x = words[w++];
      if (tag == 's' || tag == 'S') {
        out.add(x);
      } else if (tag == 'T' || tag == 'F') {
        out.add(x == 'true' || x == 'on' || x == '1');
      } else {
        final n = double.tryParse(x);
        if (n == null || !n.isFinite) return null;
        out.add(n);
      }
    }
    return out;
  }

  /// A parameter: a node with a value, whether it holds other nodes too or not (a value and its enable switch, a color and its r, g, b).
  /// pxs-core decides it.
  bool get isParam => _data?.hasValue ?? false;

  /// It holds other nodes.
  bool get isContainer =>
      arg == 0 && (isMulti || (_data?.children ?? const []).isNotEmpty);

  /// The nodes it holds, by their names.
  Map<String, RemoteNode> get children {
    if (arg != 0) return const {};
    final names = _data?.children ?? const <String>[];
    return {
      if (isMulti)
        for (var k = 1; k <= tags.length && k <= 32; k++)
          '#$k': RemoteNode._(_tree, '$path#$k'),
      for (final n in names)
        n: RemoteNode._(_tree, path == '/' ? '/$n' : '$path/$n'),
    };
  }

  /// A parameter a control can show: a one-argument type, a message of several values (as words), or one of its values.
  ParamInfo? toParamInfo() {
    if (_data == null) return null;
    if (arg != 0) return _tree.argInfo(this);
    if (isMulti) {
      final signal = kind == 'signal';
      return ParamInfo(
        path: path,
        label: _capitalised(name),
        type: ParamType.text,
        canRead: signal || access != 2,
        canWrite: !signal && (access == 0 || access & 2 != 0),
        signal: signal,
      );
    }
    final p = _data?.param;
    if (p == null) {
      // an address with no value is an action: a button, from its address alone (a plain OSC N, or an OSCQuery action)
      // (an OSCQuery action has no TYPE, only ACCESS 2: write-only)
      if (kind == 'action' ||
          type == 'N' ||
          (type.isEmpty && access == 2 && children.isEmpty)) {
        return ParamInfo(
          path: path,
          label: _capitalised(name),
          type: ParamType.trigger,
          canRead: false,
          canWrite: access & 2 != 0 || access == 0,
        );
      }
      return null;
    }
    return _info(p, access);
  }

  static String _capitalised(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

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
        // an action is written; a signal is only seen, each time one comes
        canRead: p.access & 2 == 0,
        canWrite: p.access & 2 != 0,
        signal: p.signal || p.access & 2 == 0,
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

  /// RANGE and UNIT of the messages of several values, one entry per value (pxs-core's node does not give them).
  final Map<String, Json> _described = {};
  final Map<String, ParamInfo?> _args = {};

  /// The device's own description of the node at [path] (its answer to GET).
  void describe(String path, Json node) {
    _described[path] = node;
    _args.clear();
  }

  /// The namespace changed: what was made of it is made again.
  void forget() {
    _described.clear();
    _args.clear();
  }

  /// One value of a message of several, as pxs-core sees a parameter of that type, range and unit.
  ParamInfo? argInfo(RemoteNode n) => _args.putIfAbsent(n.path, () {
    final base = RemoteNode.basePath(n.path);
    final about = _described[base] ?? const <String, dynamic>{};
    Object? at(String key) {
      final all = listOf(about[key]);
      return n.arg <= all.length ? all[n.arg - 1] : null;
    }

    final one = <String, dynamic>{'TYPE': n.type, 'ACCESS': n.access};
    final range = at('RANGE'), unit = at('UNIT');
    if (range != null) one['RANGE'] = [range];
    if (unit != null) one['UNIT'] = [unit];
    if (n.defaultValue.isNotEmpty) one['DEFAULT_VALUE'] = n.defaultValue;
    // a node with no VALUE would be an action
    one['VALUE'] = n.value.isEmpty ? [null] : n.value;
    final tree = PxsRemoteTree();
    try {
      if (!tree.load(
        jsonEncode({
          'FULL_PATH': '/',
          'CONTENTS': {'a': one},
        }),
      )) {
        return null;
      }
      final p = tree.node('/a')?.param;
      if (p == null) return null;
      final info = n._info(p, n.access);
      final name = base.substring(base.lastIndexOf('/') + 1);
      return ParamInfo(
        path: n.path,
        label: '${RemoteNode._capitalised(name)} #${n.arg}',
        type: info.type,
        canRead: info.canRead,
        canWrite: info.canWrite,
        signal: n.kind == 'signal',
        min: info.min,
        max: info.max,
        step: info.step,
        unbounded: info.unbounded,
        choices: info.choices,
        unit: info.unit,
        defaultValue: info.defaultValue,
      );
    } finally {
      tree.dispose();
    }
  });

  void clear() {
    native.clear();
    loaded = false;
    forget();
  }

  /// Replaces everything with a device's answer to GET /. false when it is not a node.
  bool load(Json json) => loadText(jsonEncode(json));

  bool loadText(String text) {
    if (!native.load(text)) return false;
    loaded = true;
    forget();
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
