// Text, messages of several values and signals with no value, against a real OSCQuery device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/core/tree.dart';
import 'package:oscqontrol/state/app_state.dart';

import '../tool/fake_device.dart';

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late FakeDevice server;
  late AppState app;
  late int dev;
  final received = <String, List<Object?>>{};

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    received.clear();
    server = buildFakeDevice();
    server.onRemoteSet = (p, v) => received[p] = v;
    await server.start();
    app = AppState();
    app.pageId = app.store.addPage('Page');
    dev = app.devices.addDevice('Fake', '127.0.0.1', server.httpPort);
    app.devices.open(dev);
    await until(() => app.devices.device(dev)!.ready);
  });

  tearDown(() async {
    await server.stop();
    await app.devices.shutdown();
  });

  Control add(String path) => app.store.byId(app.addParam(dev, path))!;

  test('words are typed and heard', () async {
    final c = add('/show/name');
    expect(c.kind, ControlKind.text);
    expect(c.widgetName, 'field');
    await until(() => app.engine.textOf(c) == 'Opening night');
    expect(app.engine.setText(c, 'Second night'), isTrue);
    await until(() => received['/show/name'] != null);
    expect(received['/show/name'], ['Second night']);
    server.set('/show/name', ['Last night']);
    await until(() => app.engine.textOf(c) == 'Last night');
  });

  test('a tile with a range of its own keeps it for several parameters', () {
    final c = add('/layer/1/speed')
      ..ownRange = true
      ..min = 0.5
      ..max = 1.5;
    expect(app.toMulti(c.id), isTrue);
    expect((c.targets.single.outMin, c.targets.single.outMax), (0.5, 1.5));
    final whole = add('/layer/2/speed');
    expect(app.toMulti(whole.id), isTrue);
    expect((whole.targets.single.outMin, whole.targets.single.outMax), (0, 4));
  });

  test('a message of several values is words as a whole', () async {
    final c = add('/clock/sync');
    expect(c.kind, ControlKind.text);
    await until(() => app.engine.textOf(c) == '120 4 "bar one"');
    expect(app.engine.setText(c, '90 3 "bar two"'), isTrue);
    await until(() => received['/clock/sync'] != null);
    expect(received['/clock/sync'], [90, 3, 'bar two']);
    // not enough words, or not a number: nothing is sent
    expect(app.engine.setText(c, '90'), isFalse);
    expect(app.engine.setText(c, 'fast 3 x'), isFalse);
  });

  test('each of its values is a parameter of its own', () async {
    final node = app.devices.node(dev, '/clock/sync')!;
    expect(node.children.keys, ['#1', '#2', '#3']);
    expect(app.devices.node(dev, '/clock/sync#4'), isNull);
    final second = add('/clock/sync#2');
    expect(second.kind, ControlKind.slider);
    expect(second.name, 'Sync #2');
    expect(app.devices.info(dev, '/clock/sync#3')!.type, ParamType.text);

    // the other values stay as they are
    app.engine.set(second, 1);
    await until(() => received['/clock/sync'] != null);
    expect(received['/clock/sync'], [120, 1, 'bar one']);

    server.set('/clock/sync', [60, 8, 'x']);
    await until(() => app.engine.numbers(second).first == 1);
  });

  test('two axes in one frame produce one complete ff message', () async {
    await until(() => app.devices.info(dev, '/clock/range#2')?.max == 200);
    final x = add('/clock/range#1');
    final y = add('/clock/range#2');
    final writes = <List<Object?>>[];
    server.onRemoteSet = (p, v) {
      if (p == '/clock/range') writes.add(v);
    };
    app.engine.set(x, 35.5);
    app.engine.set(y, 155.25);
    await until(() => writes.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(writes, [
      [35.5, 155.25],
    ]);
  });

  test('a value of several has the range the device gives it', () async {
    await until(() => app.devices.info(dev, '/clock/range#2')?.max == 200);
    final c = add('/clock/range#2');
    expect((c.min, c.max), (0, 200));
    await until(() => app.engine.numbers(c).first == 20);
  });

  test('a node of several values adds one control each', () {
    expect(app.countNode(dev, '/clock/sync'), 3);
    expect(app.addNode(dev, '/clock/sync', asPage: false), 3);
    // under a node that holds it, a message is one text field
    expect(app.countNode(dev, '/clock'), 3);
  });

  test('a signal with no value is a lamp that counts what comes', () async {
    final c = add('/clock/beat');
    expect(c.kind, ControlKind.button);
    expect(c.signal, isTrue);
    expect(c.widgetName, 'led');
    final before = app.engine.numbers(c).first;
    // the listening starts a moment after the tile is there
    final end = DateTime.now().add(const Duration(seconds: 4));
    while (app.engine.numbers(c).first == before) {
      if (DateTime.now().isAfter(end)) fail('no beat came');
      server.fire('/clock/beat', const []);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // pressing it sends nothing
    app.engine.press(c, true);
    app.engine.press(c, false);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(received['/clock/beat'], isNull);
  });

  test('text is kept in the file', () async {
    final c = add('/show/name');
    await until(() => app.engine.textOf(c) == 'Opening night');
    c.text = 'Kept';
    final back = Control.fromJson(c.toJson());
    expect((back.kind, back.text), (ControlKind.text, 'Kept'));
  });
}
