// The widgets on the explorer's rows follow their parameter: written from the page, from the row, or changed by the device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/controls/discrete.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:pxs_flutter/pxs_flutter.dart' show PxsUdpSender;

import '../tool/fake_device.dart';

void main() {
  tearDown(PxsUdpSender.shared.close);

  testWidgets('a switch on a row of the explorer shows what the parameter is', (
    tester,
  ) async {
    HttpOverrides.global = null;
    const path = '/layer/1/enable';
    // made in real time: a future made in the test's zone completes only at a pump, and stop() waits for one
    final server = (await tester.runAsync(() async => buildFakeDevice()))!;
    final app = AppState();
    app.prefs.haptics = false;
    app.prefs.explorerWidgets = true;
    app.pageId = app.store.addPage('Page');

    /// Real time for the sockets, then frames, until [ok].
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 200 && !ok(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(ok(), isTrue);
    }

    final dev = (await tester.runAsync(() async {
      await server.start();
      final id = app.devices.addDevice('Fake', '127.0.0.1', server.httpPort);
      app.devices.open(id);
      for (var i = 0; i < 200 && !app.devices.device(id)!.ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return id;
    }))!;
    app.explorerAutoOpened = true;
    app.explorerDevicesOpen.add(dev);
    app.explorerOpen.addAll(['$dev:/layer', '$dev:/layer/1']);
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(home: Scaffold(body: Explorer())),
      ),
    );
    await tester.pump();

    Finder shows(String text) =>
        find.descendant(of: find.byType(SwitchTile), matching: find.text(text));
    Future<void> becomes(bool on) async {
      await until(() => shows(on ? "On" : "Off").evaluate().length == 1);
    }

    expect(find.byType(SwitchTile), findsOneWidget);

    // changed by the device, no tile of the page showing it
    server.set(path, [false]);
    await becomes(false);
    server.set(path, [true]);
    await becomes(true);

    // pressed on the row itself
    await tester.tap(find.byType(SwitchTile));
    await becomes(false);

    // pressed on a tile of the page
    final tile = app.store.byId(app.addParam(dev, path))!;
    app.engine.set(tile, 1);
    await becomes(true);

    // the tile gone, the row still hears
    app.store.controls.remove(tile);
    app.engine.reindex();
    server.set(path, [false]);
    await becomes(false);

    // the row gone, its address is let go; a tile still bound would keep it
    bool heard() => app.devices.device(dev)!.heard.containsKey(path);
    app.addParam(dev, path);
    await tester.pumpWidget(const SizedBox());
    expect(heard(), isTrue);
    app.store.controls.clear();
    app.engine.reindex();
    expect(heard(), isFalse);

    // The client first spoke from a widget, so its socket writes in the test's zone: pumped until it has hung up. A server that goes before
    // makes it write to nobody, and Dart's report of that error comes after the socket is destroyed.
    await tester.runAsync(app.devices.shutdown);
    await until(() => server.service.webSockets == 0);
    await tester.runAsync(server.stop);
    app.dispose();
  });
}
