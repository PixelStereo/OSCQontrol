// A device to test against: the kind of OSCQuery tree a media server or a mapper has (layers with opacity, a switch, a choice, an action, a master, a
// show, a signal), served by pxs-core's tree and pxs-flutter's service. Run it:  dart run tool/fake_device.dart [httpPort] [oscPort]
// (needs pxs-core's library: PXS_C_LIBRARY=/path/to/libpxs_c.dylib).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:pxs_flutter/pxs_flutter.dart'
    show Pxs, PxsOscQueryService, PxsTree;

class FakeDevice {
  FakeDevice(this.name) : tree = PxsTree() {
    service = PxsOscQueryService(tree, name: name);
  }

  final String name;
  final PxsTree tree;
  late final PxsOscQueryService service;
  final Map<String, List<Object?>> _values = {};

  /// Something other than the device wrote a value (a message came in).
  void Function(String path, List<Object?> values)? onRemoteSet;

  int get httpPort => service.httpPort;
  int get oscPort => service.oscPort;

  /// A node with a value: written, it is kept and reported; read, it is what it holds.
  void node(
    String path,
    String type, {
    int access = 3,
    double? min,
    double? max,
    List<String> vals = const [],
    List<Object?> value = const [],
    List<Object?> defaults = const [],
    String description = '',
  }) {
    _values[path] = value;
    final args = type.split('').where((c) => c != '[' && c != ']').length;
    tree.addNode(
      path,
      type,
      access: access,
      description: description,
      min: min == null || max == null ? null : List.filled(args, min),
      max: min == null || max == null ? null : List.filled(args, max),
      vals: vals,
      defaults: defaults,
      get: access & 1 != 0 && value.isNotEmpty ? () => _values[path]! : null,
      set: access & 2 != 0
          ? (v) {
              _values[path] = v;
              onRemoteSet?.call(path, v);
              return true;
            }
          : null,
    );
  }

  void action(String path) => tree.addAction(path, 'N', (_) {
    onRemoteSet?.call(path, const []);
    return true;
  });

  /// The device changes a value: whoever listens is told.
  void set(String path, List<Object?> values) {
    _values[path] = values;
    tree.changed(path);
  }

  /// The device emits a signal.
  void fire(String path, List<Object?> args) => tree.fire(path, args);

  Future<void> start({int httpPort = 0, int oscPort = 0}) =>
      service.start(httpPort: httpPort, oscPort: oscPort, advertise: false);

  Future<void> stop() async {
    await service.stop();
    tree.dispose();
  }
}

FakeDevice buildFakeDevice() {
  final s = FakeDevice('Fake Media Server');
  for (final i in [1, 2]) {
    final p = '/layer/$i';
    s.node(
      '$p/opacity',
      'f',
      min: 0,
      max: 1,
      value: [0.8],
      defaults: [1.0],
      description: 'How opaque layer $i is',
    );
    s.node('$p/enable', 'T', value: [true]);
    s.node(
      '$p/blend',
      's',
      vals: ['Normal', 'Add', 'Screen', 'Multiply'],
      value: ['Normal'],
    );
    s.node('$p/speed', 'f', min: 0, max: 4, value: [1.0]);
    s.node('$p/rotate', 'f', min: -180, max: 180, value: [0.0]);
    s.node('$p/position/x', 'f', min: -1, max: 1, value: [0.0]);
    s.node('$p/position/y', 'f', min: -1, max: 1, value: [0.0]);
    s.action('$p/clear');
  }
  s.node('/master/level', 'f', min: 0, max: 1, value: [1.0]);
  s.node('/master/blackout', 'T', value: [false]);
  s.node('/show/cue', 'i', min: 1, max: 50, value: [1]);
  s.action('/show/go');
  s.node('/audio/bpm', 'f', access: 1, min: 60, max: 180, value: [120.0]);
  s.tree.addSignal('/audio/peak', 'f'); // a signal: the level of the sound
  s.node('/show/name', 's', value: ['Opening night']);
  s.node('/clock/sync', 'iis', value: [120, 4, 'bar one']);
  s.node('/clock/range', 'ff', min: 0, max: 200, value: [10.0, 20.0]);
  s.tree.addSignal('/clock/beat'); // a signal with no value
  return s;
}

Future<void> main(List<String> args) async {
  Pxs.open(path: Platform.environment['PXS_C_LIBRARY']);
  final http = args.isNotEmpty ? int.parse(args[0]) : 5678;
  final osc = args.length > 1 ? int.parse(args[1]) : 9000;
  final s = buildFakeDevice();
  s.onRemoteSet = (path, values) => stdout.writeln('$path $values');
  await s.service.start(httpPort: http, oscPort: osc);
  stdout.writeln('${s.name}: HTTP ${s.httpPort}, OSC ${s.oscPort}');
  var t = 0.0;
  Timer.periodic(const Duration(milliseconds: 50), (_) {
    t += 0.05;
    s.fire('/audio/peak', [0.5 + 0.45 * math.sin(t * 3) * math.sin(t * 0.7)]);
    s.set('/audio/bpm', [120.0 + 8 * math.sin(t * 0.3)]);
    if ((t * 20).round() % 20 == 0) s.fire('/clock/beat', const []);
  });
}
