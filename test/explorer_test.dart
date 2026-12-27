import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pxs_flutter/pxs_flutter.dart' show PxsUdpSender;

import '../tool/fake_device.dart';

void main() {
  // The shared socket is asked for under the simulated clock of a test: that
  // wait never ends in the next one, so each test asks for its own.
  tearDown(PxsUdpSender.shared.close);

  testWidgets('the explorer shows a device and puts a parameter on the page', (
    tester,
  ) async {
    final app = AppState();
    app.prefs.haptics = false;
    app.store.addPage('Page');
    app.pageId = app.pages.first.id;
    var done = false;
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(body: Explorer(onDone: () => done = true)),
        ),
      ),
    );
    expect(find.text('Looking for devices…'), findsOneWidget);

    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    app.devices.addPoint(id, OscPoint(path: '/master/level'));
    app.devices.addPoint(id, OscPoint(path: '/master/blackout', type: 'T'));
    app.devices.addPoint(id, OscPoint(path: '/show/go', type: 'N'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(
      const Duration(milliseconds: 100),
    ); // its address is known: a device that is alone is unfolded
    expect(find.text('Plain'), findsOneWidget);
    expect(find.text('master'), findsOneWidget);
    await tester.tap(find.text('master'));
    await tester.pump();
    expect(find.text('level'), findsOneWidget);
    expect(find.text('blackout'), findsOneWidget);

    // the filter
    await tester.enterText(find.byType(TextField), 'blackout');
    await tester.pump();
    final inList = find.descendant(
      of: find.byType(ListView),
      matching: find.text('blackout'),
    );
    expect(inList, findsOneWidget);
    expect(find.text('level'), findsNothing);

    // the + button puts it on the page and keeps the explorer open with a way out
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded).first);
    await tester.pump();
    expect(
      app.store.controls.where((c) => c.kind == ControlKind.toggle),
      hasLength(1),
    );
    expect(find.text('Added blackout'), findsOneWidget);
    expect(done, isFalse);
    await tester.tap(find.text('Done'));
    expect(done, isTrue);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });

  testWidgets('words, several values and signals are put on the page', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = (await tester.runAsync(() async => buildFakeDevice()))!;
    final app = AppState();
    app.prefs.haptics = false;
    app.pageId = app.store.addPage('Page');
    // the sockets are real: they need the real clock
    final dev = await tester.runAsync(() async {
      await server.start();
      final id = app.devices.addDevice('Fake', '127.0.0.1', server.httpPort);
      app.devices.open(id);
      for (var i = 0; i < 200 && !app.devices.device(id)!.ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return id;
    });
    expect(app.devices.device(dev!)!.ready, isTrue);
    app.explorerAutoOpened = true;
    app.explorerDevicesOpen.add(dev);
    app.explorerOpen.addAll(['$dev:/clock', '$dev:/clock/sync']);
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(body: Explorer(onDone: () {})),
        ),
      ),
    );
    await tester.pump();

    Finder row(String name) => find
        .ancestor(of: find.text(name), matching: find.byType(InkWell))
        .first;
    Future<void> addRow(String name) async {
      await tester.tap(
        find.descendant(
          of: row(name),
          matching: find.byIcon(Icons.add_circle_outline_rounded),
        ),
      );
      await tester.pump();
    }

    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#3'), findsOneWidget);
    expect(find.text('N · signal'), findsOneWidget);
    await addRow('sync');
    await addRow('#2');
    await addRow('beat');
    expect(
      [
        for (final c in app.store.controls)
          if (c.kind != ControlKind.group) c.widgetName,
      ],
      ['field', 'slim', 'led'],
    );

    await tester.pumpWidget(const SizedBox());
    // the client hangs up before the server goes, its socket pumped (see explorer_inline_live_test.dart)
    await tester.runAsync(app.devices.shutdown);
    for (var i = 0; i < 200 && server.service.webSockets != 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(server.service.webSockets, 0);
    await tester.runAsync(server.stop);
    app.dispose();
  });
}
