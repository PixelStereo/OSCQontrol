import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/kadran_device.dart';

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test('Kadran drives itself through its own OSCQuery device', () async {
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
    final self = KadranDevice(app);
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

    expect(other.devices.info(id, '/kadran/page'), isNotNull);
    expect(other.devices.info(id, '/kadran/controls/one/master')!.max, 1);
    expect(
      other.devices.number(id, '/kadran/controls/one/master'),
      closeTo(0.25, 1e-9),
    );
    expect(other.devices.node(id, '/kadran/controls/two/lamp')!.type, 'T');

    // another Kadran sets the fader
    other.devices.write(id, '/kadran/controls/one/master', [0.8]);
    await until(() => (app.engine.raw(fader).first - 0.8).abs() < 1e-6);

    // and changes the page
    other.devices.write(id, '/kadran/page', [2]);
    await until(() => app.pageId == p2);

    // what is done on the page is told back
    other.devices.listen(id, '/kadran/controls/one/master');
    app.engine.set(fader, 0.4);
    await until(
      () =>
          (other.devices.number(id, '/kadran/controls/one/master') ?? 0) == 0.4,
    );

    // the next page
    other.devices.write(id, '/kadran/pages/next', const [null]);
    await until(() => app.pageId == p1);
  });
}
