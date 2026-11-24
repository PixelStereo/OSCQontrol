// What an OSCQuery device says about itself: its namespace (nodes, types, ranges, values), and for each leaf
// what a control can make of it (ParamInfo).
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
    this.resetPath = '',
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
  final String resetPath;

  bool get isNumber => type == ParamType.float || type == ParamType.int;
}

class RemoteNode {
  RemoteNode(this.name);

  final String name;
  String path = '';
  String type = '';
  String description = '';
  String resetPath = '';
  int access = 0; // 1 read, 2 write, 3 both
  String kind = ''; // 'action', 'signal' or '' (a parameter or a container)
  List<dynamic> range = const [];
  List<dynamic> value = const [];
  List<dynamic> defaultValue = const [];
  List<String> unit = const [];
  List<String> tags = const [];
  final Map<String, RemoteNode> children = {};

  bool get isLeaf => children.isEmpty && type.isNotEmpty;

  /// A parameter: it has a type, whether it has children too or not (a value and its enable switch, a color and its
  /// r, g, b).
  bool get isParam => type.isNotEmpty;
  bool get isContainer => children.isNotEmpty;

  /// A parameter a control can show (a one-argument type); null for the rest.
  ParamInfo? toParamInfo() {
    if (type.length != 1) return null;
    if (kind == 'signal' && type == 'N') {
      return null; // an event with nothing to show
    }
    final isSignal = kind == 'signal';
    final r = range.isNotEmpty ? mapOf(range[0]) : <String, dynamic>{};
    final label = name.isEmpty
        ? name
        : name[0].toUpperCase() + name.substring(1);
    final acc = isSignal ? 1 : (access != 0 ? access : 3);
    final readable = acc & 1 != 0, writable = acc & 2 != 0;
    final Object? def = defaultValue.isNotEmpty ? defaultValue[0] : null;
    final u = unit.isNotEmpty ? unit[0] : '';
    final t = type;
    if (t == 'f' || t == 'd' || t == 'i' || t == 'h') {
      final isInt = t == 'i' || t == 'h';
      final bounded =
          r['MIN'] is num &&
          r['MAX'] is num &&
          (r['MAX'] as num) > (r['MIN'] as num);
      final lo = bounded ? (r['MIN'] as num).toDouble() : 0.0;
      final hi = bounded ? (r['MAX'] as num).toDouble() : 1.0;
      return ParamInfo(
        path: path,
        label: label,
        type: isInt ? ParamType.int : ParamType.float,
        canRead: readable,
        canWrite: writable,
        signal: isSignal,
        min: lo,
        max: hi,
        step: isInt ? 1 : (hi - lo) / 100.0,
        unbounded: !bounded,
        unit: u,
        defaultValue: def,
        resetPath: resetPath,
      );
    }
    if (t == 'T' || t == 'F') {
      return ParamInfo(
        path: path,
        label: label,
        type: ParamType.bool,
        canRead: readable,
        canWrite: writable,
        signal: isSignal,
        unit: u,
        defaultValue: def,
        resetPath: resetPath,
      );
    }
    if (t == 's') {
      final vals = listOf(r['VALS']);
      return ParamInfo(
        path: path,
        label: label,
        type: vals.isEmpty ? ParamType.text : ParamType.choice,
        canRead: readable,
        canWrite: writable,
        signal: isSignal,
        choices: [for (final v in vals) strOf(v)],
        defaultValue: def,
        resetPath: resetPath,
      );
    }
    if (t == 'N') {
      return ParamInfo(
        path: path,
        label: label,
        type: ParamType.trigger,
        canRead: false,
        canWrite: true,
        resetPath: resetPath,
      );
    }
    return null;
  }
}

class RemoteTree {
  RemoteNode root = RemoteNode('');
  bool loaded = false;

  void clear() {
    root = RemoteNode('');
    loaded = false;
  }

  bool load(Json json) {
    if (!json.containsKey('FULL_PATH') && !json.containsKey('CONTENTS')) {
      return false;
    }
    final node = RemoteNode('');
    if (!_parse(json, node, 0)) return false;
    if (node.path.isEmpty) node.path = '/';
    root = node;
    loaded = true;
    return true;
  }

  static List<dynamic> _perArgument(Object? v, int arguments) {
    if (v is List) return v;
    if (v == null) return const [];
    return List.filled(arguments < 1 ? 1 : arguments, v);
  }

  static List<String> _strings(Object? v, int arguments) => [
    for (final e in _perArgument(v, arguments)) e is String ? e : '',
  ];

  static bool _parse(Json o, RemoteNode out, int depth) {
    if (depth > 64) return false;
    out.path = strOf(o['FULL_PATH']);
    out.type = strOf(o['TYPE']);
    out.description = strOf(o['DESCRIPTION']);
    out.resetPath = strOf(o['NYXMAP_RESET']);
    out.access = clampI(intOf(o['ACCESS'], 0), 0, 3);
    if (!o.containsKey('CONTENTS') &&
        !o.containsKey('VALUE') &&
        out.type.isNotEmpty) {
      out.kind = out.access == 2 ? 'action' : (out.access == 1 ? 'signal' : '');
    }
    final args = OscTypeCount.of(out.type);
    out.range = _perArgument(o['RANGE'], args);
    out.value = _perArgument(o['VALUE'], args);
    out.defaultValue = _perArgument(o['DEFAULT_VALUE'], args);
    out.unit = _strings(o['UNIT'], args);
    out.tags = [for (final t in listOf(o['TAGS'])) strOf(t)];
    final contents = mapOf(o['CONTENTS']);
    for (final e in contents.entries) {
      if (e.value is! Map) continue;
      final child = RemoteNode(e.key);
      if (!_parse(mapOf(e.value), child, depth + 1)) return false;
      if (child.path.isEmpty) {
        child.path = '${out.path == '/' ? '' : out.path}/${e.key}';
      }
      out.children[e.key] = child;
    }
    // NyxMap puts the reset address under the parameter it resets (…/opacity/reset). It is kept in resetPath, not in
    // the tree: as a child it would turn the parameter into a container and leave only the reset to pick.
    if (out.type.isNotEmpty && out.resetPath.isNotEmpty) {
      out.children.removeWhere((_, c) => c.path == out.resetPath);
    }
    return true;
  }

  RemoteNode? find(String path) {
    var n = root;
    for (final part in path.split('/')) {
      if (part.isEmpty) continue;
      final c = n.children[part];
      if (c == null) return null;
      n = c;
    }
    return n;
  }

  bool setValue(String path, List<dynamic> value) {
    final n = find(path);
    if (n == null) return false;
    n.value = value;
    return true;
  }

  /// Changes when the namespace changes (not when a value does).
  String get signature {
    final b = StringBuffer();
    void walk(RemoteNode n) {
      b
        ..write(n.path)
        ..write('|')
        ..write(n.type)
        ..write('|')
        ..write(n.access)
        ..write('|')
        ..write(n.kind)
        ..write('|')
        ..write(n.range)
        ..write('\n');
      for (final c in n.children.values) {
        walk(c);
      }
    }

    walk(root);
    return b.toString();
  }

  /// Every parameter under [from] (the whole tree by default), in order.
  List<RemoteNode> leaves([RemoteNode? from]) {
    final out = <RemoteNode>[];
    void walk(RemoteNode n) {
      if (n.isParam) out.add(n);
      for (final c in n.children.values) {
        walk(c);
      }
    }

    walk(from ?? root);
    return out;
  }
}

class OscTypeCount {
  /// The arguments of a type tag string (the brackets of an array not counted).
  static int of(String type) =>
      type.split('').where((c) => c != '[' && c != ']').length;
}
