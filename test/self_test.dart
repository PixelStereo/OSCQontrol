import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/oscqontrol_device.dart';

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test('OSCQontrol drives itself through its own OSCQuery device', () async {
    final app = AppState();
    final p1 = app.store.addPage('One');
    final p2 = app.store.addPage('Two');
    final fader = Control(name: 'Master')
      ..widget = 'fader'
      ..value = 0.25;
    app.store.add(fader, page: p1);
    final sw = Control(kind: ControlKind.toggle, name: 'Lamp');
    app.store.add(sw, page: p2);
    app.store.changed();
    app.pageId = p1;
    final self = OSCQontrolDevice(app);
    await self.start();
    addTearDown(() async {
      await self.stop();
      await app.devices.shutdown();
    });

    final other = AppState();
    addTearDown(() async => other.devices.shutdown());
    final id = other.devices.addDevice('OSCQontrol', '127.0.0.1', self.httpPort);
    other.devices.open(id);
    await until(() => other.devices.device(id)!.ready);

    expect(other.devices.info(id, '/oscqontrol/page'), isNotNull);
    expect(other.devices.info(id, '/oscqontrol/controls/one/master')!.max, 1);
    expect(
      other.devices.number(id, '/oscqontrol/controls/one/master'),
      closeTo(0.25, 1e-9),
    );
    expect(other.devices.node(id, '/oscqontrol/controls/two/lamp')!.type, 'T');

    // another OSCQontrol sets the fader
    other.devices.write(id, '/oscqontrol/controls/one/master', [0.8]);
    await until(() => (app.engine.raw(fader).first - 0.8).abs() < 1e-6);

    // and changes the page
    other.devices.write(id, '/oscqontrol/page', [2]);
    await until(() => app.pageId == p2);

    // what is done on the page is told back
    other.devices.listen(id, '/oscqontrol/controls/one/master');
    app.engine.set(fader, 0.4);
    await until(
      () =>
          (other.devices.number(id, '/oscqontrol/controls/one/master') ?? 0) == 0.4,
    );

    // the next page
    other.devices.write(id, '/oscqontrol/pages/next', const [null]);
    await until(() => app.pageId == p1);
  });

  test('what may not be written is announced read only, as soon as it is so', () async {
    final app = AppState();
    final page = app.store.addPage('One');
    final choice = Control(kind: ControlKind.choice, name: 'Look')
      ..choices = ['a', 'b'];
    app.store.add(choice, page: page);
    final pad = Control(kind: ControlKind.pad, name: 'Move');
    app.store.add(pad, page: page);
    final fader = Control(name: 'Level')..widget = 'fader';
    app.store.add(fader, page: page);
    app.store.changed();
    final self = OSCQontrolDevice(app);
    await self.start();
    addTearDown(() async {
      await self.stop();
      await app.devices.shutdown();
    });
    Future<Map<String, dynamic>> node(String name) async {
      final http = HttpClient();
      final r = await (await http.getUrl(
        Uri.parse(
          'http://127.0.0.1:${self.httpPort}/oscqontrol/controls/one/$name',
        ),
      )).close();
      final text = await utf8.decoder.bind(r).join();
      http.close();
      return jsonDecode(text) as Map<String, dynamic>;
    }

    for (final name in ['look', 'move', 'level']) {
      expect((await node(name))['ACCESS'], 3, reason: name);
    }
    for (final c in [choice, pad, fader]) {
      c.readOnly = true;
    }
    fader.def = 0.75;
    app.store.changed();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    for (final name in ['look', 'move', 'level']) {
      expect((await node(name))['ACCESS'], 1, reason: name);
    }
    expect((await node('level'))['DEFAULT_VALUE'], [0.75]);
  });
}
