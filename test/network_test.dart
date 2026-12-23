import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/core/filters.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:pxs_flutter/pxs_flutter.dart' show PxsOscQueryClient;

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
    dev = app.devices.addDevice('Fake', '127.0.0.1', server.httpPort);
    app.devices.open(dev);
    await until(() => app.devices.device(dev)!.ready);
  });

  tearDown(() async {
    await server.stop();
    await app.devices.shutdown();
  });

  test('the namespace is read and parameters understood', () {
    final info = app.devices.info(dev, '/layer/1/opacity')!;
    expect(info.max, 1);
    expect(
      app.devices.info(dev, '/layer/1/blend')!.choices,
      contains('Screen'),
    );
    expect(app.devices.info(dev, '/layer/1/clear')!.type.name, 'trigger');
    expect(app.devices.number(dev, '/layer/1/opacity'), closeTo(0.8, 1e-9));
  });

  test('a slider on the page sets the device', () async {
    final id = app.addParam(dev, '/layer/1/opacity');
    expect(id, isNot(0));
    final c = app.store.byId(id)!;
    expect(c.kind, ControlKind.slider);
    app.engine.begin(c);
    app.engine.input(c, [0.25]);
    app.engine.end(c);
    await until(() => received.containsKey('/layer/1/opacity'));
    expect(received['/layer/1/opacity']![0], closeTo(0.25, 1e-6));
  });

  test('a switch, a choice and a trigger', () async {
    final sw = app.store.byId(app.addParam(dev, '/layer/1/enable'))!;
    app.engine.set(sw, 0);
    await until(() => received['/layer/1/enable'] != null);
    expect(received['/layer/1/enable'], [false]);

    final ch = app.store.byId(app.addParam(dev, '/layer/1/blend'))!;
    expect(ch.kind, ControlKind.choice);
    app.engine.set(ch, 2);
    await until(() => received['/layer/1/blend'] != null);
    expect(received['/layer/1/blend'], ['Screen']);

    final go = app.store.byId(app.addParam(dev, '/show/go'))!;
    app.engine.press(go, true);
    app.engine.press(go, false);
    await until(() => received.containsKey('/show/go'));
  });

  test('what the device says comes back to the tile', () async {
    final c = app.store.byId(app.addParam(dev, '/master/level'))!;
    app.engine.reindex();
    server.set('/master/level', [0.1]);
    await until(() => (app.engine.numbers(c).first - 0.1).abs() < 1e-6);
  });

  test('a device that comes back is heard again', () async {
    final c = app.store.byId(app.addParam(dev, '/master/level'))!;
    final port = server.httpPort;
    await server.stop();
    server = buildFakeDevice();
    await server.start(httpPort: port);
    app.devices.open(dev);
    await until(() => app.devices.device(dev)!.ready);
    server.set('/master/level', [0.1]);
    await until(() => (app.engine.numbers(c).first - 0.1).abs() < 1e-6);
  });

  test('a device absent at first is heard once it is there', () async {
    app.addParam(dev, '/master/level');
    final doc = app.toDocument();
    final port = server.httpPort;
    await server.stop();
    final app2 = AppState();
    addTearDown(app2.devices.shutdown);
    expect(app2.loadDocument(doc), isNull);
    final d = app2.devices.devices.single;
    await until(() => d.state == DeviceState.failed);
    server = buildFakeDevice();
    await server.start(httpPort: port);
    app2.devices.open(d.id);
    await until(() => d.ready);
    server.set('/master/level', [0.1]);
    final c = app2.store.controls.single;
    await until(() => (app2.engine.numbers(c).first - 0.1).abs() < 1e-6);
  });

  // a freed tree refuses to be read: that is how it is known to be
  void expectFreed(PxsOscQueryClient c) =>
      expect(() => c.tree.signature(), throwsStateError);

  // what still holds the device reads that there is nothing any more
  void expectEmpty(Device d) {
    expect(d.state, DeviceState.idle);
    expect(d.tree.root.children, isEmpty);
    expect(d.tree.leaves(), isEmpty);
  }

  test('opening again frees the client it replaces', () async {
    final d = app.devices.device(dev)!;
    // the first is ready, the second is stopped while it connects
    final first = d.client!;
    app.devices.open(dev);
    final second = d.client!;
    app.devices.open(dev);
    expectFreed(first);
    expectFreed(second);
    await until(() => d.ready);
    expect(d.tree.find('/clock/range'), isNotNull);
  });

  test('a device removed frees its client', () async {
    final d = app.devices.device(dev)!;
    var told = 0;
    // removed as soon as it is read, while it is asked for its ranges: they come too late to be told
    app.devices.onTree = (_) {
      told++;
      scheduleMicrotask(() => app.devices.remove(dev));
    };
    app.devices.open(dev);
    final old = d.client!;
    await until(() => told > 0);
    expect(app.devices.devices, isEmpty);
    expectFreed(old);
    expectEmpty(d);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(told, 1);
  });

  test('a device that went away frees its client', () async {
    final d = app.devices.device(dev)!;
    await server.stop();
    app.devices.open(dev);
    final old = d.client!;
    await until(() => d.state == DeviceState.failed);
    app.devices.pruneDevices();
    expect(app.devices.devices, isEmpty);
    expectFreed(old);
    expectEmpty(d);
  });

  test('shutting down frees every client, once', () async {
    final d = app.devices.device(dev)!, old = d.client!;
    await app.devices.shutdown();
    expectFreed(old);
    expectEmpty(d);
    await app.devices.shutdown();
  });

  test('a macro sends to all its targets', () async {
    final id = app.addMacro([
      (dev, '/layer/1/opacity'),
      (dev, '/layer/2/opacity'),
      (dev, '/layer/1/rotate'),
    ], 'slider');
    final c = app.store.byId(id)!;
    expect(c.targets, hasLength(3));
    app.engine.set(c, 0.5);
    await until(() => received.length >= 3);
    expect(received['/layer/1/opacity']![0], closeTo(0.5, 1e-6));
    expect(received['/layer/1/rotate']![0], closeTo(0, 1e-6));
  });

  test('a pad over two numbers', () async {
    final id = app.addPad(dev, '/layer/1/position/x', '/layer/1/position/y');
    final c = app.store.byId(id)!;
    app.engine.begin(c);
    app.engine.input(c, [1, 0]);
    app.engine.end(c);
    await until(() => received.length >= 2);
    expect(received['/layer/1/position/x']![0], closeTo(1, 1e-6));
    expect(received['/layer/1/position/y']![0], closeTo(-1, 1e-6));
  });

  test('a filter smooths what is sent', () async {
    final c = app.store.byId(app.addParam(dev, '/layer/1/speed'))!;
    app.update(
      c.id,
      (x) => x.filters = [
        (FilterStage(FilterKind.weightedAverage)..a = 0.2).toJson(),
      ],
    );
    app.engine.set(c, 0); // the filter starts where its input is
    await until(() => received['/layer/1/speed'] != null);
    app.engine.set(c, 4);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final first = received['/layer/1/speed']![0] as double;
    expect(first, lessThan(4));
    await until(
      () => ((received['/layer/1/speed']![0] as double) - 4).abs() < 0.2,
      ms: 3000,
    );
  });

  test('a node adds the controls it holds', () {
    final before = app.store.controls.length;
    final n = app.addNode(dev, '/layer/1', asPage: true);
    expect(n, 8);
    expect(app.store.controls.length, before + 9); // and the page
    expect(app.pages, hasLength(1));
  });

  test('the interface round-trips through a document', () {
    app.addParam(dev, '/layer/1/opacity');
    app.addMacro([(dev, '/layer/1/speed'), (dev, '/layer/2/speed')], 'switch');
    app.store.newView('One');
    final doc = app.toDocument();
    final app2 = AppState();
    expect(app2.loadDocument(doc), isNull);
    expect(app2.store.controls.length, app.store.controls.length);
    expect(app2.store.viewNames, ['One']);
    expect(app2.devices.devices, hasLength(1));
    expect(app2.devices.devices.first.name, 'Fake');
  });

  test('a plain OSC device sends what is set', () async {
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', server.oscPort);
    expect(
      app.devices.addPoint(
        id,
        OscPoint(path: '/layer/2/opacity', type: 'f', min: 0, max: 1),
      ),
      isTrue,
    );
    expect(app.devices.addPoint(id, OscPoint(path: 'bad', type: 'f')), isFalse);
    await until(() => app.devices.device(id)!.ready);
    final c = app.store.byId(app.addParam(id, '/layer/2/opacity'))!;
    app.engine.set(c, 0.3);
    await until(() => received['/layer/2/opacity'] != null);
    expect(received['/layer/2/opacity']![0], closeTo(0.3, 1e-6));
  });

  test('a reset writes the default value the device announces', () async {
    expect(app.devices.info(dev, '/layer/1/opacity')!.defaultValue, 1.0);
    expect(app.countNode(dev, '/layer/1'), 8); // no reset node among them
    final c = app.store.byId(app.addParam(dev, '/layer/1/opacity'))!;
    expect(app.engine.canReset(c), isTrue);
    app.engine.reset(c);
    await until(() => received.containsKey('/layer/1/opacity'));
    expect(received['/layer/1/opacity']![0], closeTo(1.0, 1e-6));
  });
}
