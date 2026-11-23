// A small OSCQuery device to try Kadran with: `dart run tool/fake_device.dart [httpPort] [oscPort]`, then add it
// by hand in Kadran as 127.0.0.1:5678 (or the address of this computer from an iPhone).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:osckadran/net/oscquery_server.dart';

OscQueryServer buildFakeDevice() {
  final s = OscQueryServer('Fake Media Server');
  for (final i in [1, 2]) {
    final p = '/layer/$i';
    s.add(
      '$p/opacity',
      type: 'f',
      min: 0,
      max: 1,
      value: [0.8],
      description: 'How opaque layer $i is',
    ).resetPath = '$p/opacity_reset';
    s.add('$p/opacity_reset', type: 'N', access: 2);
    s.add('$p/enable', type: 'T', value: [true]);
    s.add(
      '$p/blend',
      type: 's',
      vals: ['Normal', 'Add', 'Screen', 'Multiply'],
      value: ['Normal'],
    );
    s.add('$p/speed', type: 'f', min: 0, max: 4, value: [1.0]);
    s.add('$p/rotate', type: 'f', min: -180, max: 180, value: [0.0]);
    s.add('$p/position/x', type: 'f', min: -1, max: 1, value: [0.0]);
    s.add('$p/position/y', type: 'f', min: -1, max: 1, value: [0.0]);
    s.add('$p/clear', type: 'N', access: 2);
  }
  s.add('/master/level', type: 'f', min: 0, max: 1, value: [1.0]);
  s.add('/master/blackout', type: 'T', value: [false]);
  s.add('/show/cue', type: 'i', min: 1, max: 50, value: [1]);
  s.add('/show/go', type: 'N', access: 2);
  s.add('/audio/bpm', type: 'f', access: 1, min: 60, max: 180, value: [120.0]);
  s.add(
    '/audio/peak',
    type: 'f',
    access: 1,
    min: 0,
    max: 1,
    description: 'A signal: the level of the sound',
  );
  return s;
}

Future<void> main(List<String> args) async {
  final http = args.isNotEmpty ? int.parse(args[0]) : 5678;
  final osc = args.length > 1 ? int.parse(args[1]) : 9000;
  final s = buildFakeDevice();
  s.onRemoteSet = (path, values) => stdout.writeln('$path $values');
  await s.start(httpPort: http, oscPort: osc);
  stdout.writeln('${s.name}: HTTP ${s.httpPort}, OSC ${s.oscPort}');
  var t = 0.0;
  Timer.periodic(const Duration(milliseconds: 50), (_) {
    t += 0.05;
    s.fire('/audio/peak', [0.5 + 0.45 * math.sin(t * 3) * math.sin(t * 0.7)]);
    s.set('/audio/bpm', [120.0 + 8 * math.sin(t * 0.3)]);
  });
}
