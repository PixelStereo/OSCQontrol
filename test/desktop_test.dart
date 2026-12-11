import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/ui/canvas.dart';
import 'package:oscqontrol/ui/desktop.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/inspector.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:oscqontrol/ui/tile.dart';

void main() {
  AppState page() {
    final app = AppState();
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    app.devices.addPoint(id, OscPoint(path: '/a'));
    app.addParam(id, '/a');
    return app;
  }

  testWidgets('the keyboard of a computer edits the page', (tester) async {
    final app = page();
    var sidebar = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PageShortcuts(
          app: app,
          onSidebar: () => sidebar++,
          child: const Material(child: TextField()),
        ),
      ),
    );
    await tester.pump();

    Future<void> command(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await command(LogicalKeyboardKey.keyE);
    expect(app.editing, isTrue);
    await command(LogicalKeyboardKey.keyK);
    expect(sidebar, 1);
    await command(LogicalKeyboardKey.keyA);
    expect(app.selected, hasLength(1));
    await command(LogicalKeyboardKey.keyC);
    await command(LogicalKeyboardKey.keyV);
    expect(app.store.controls.where((c) => !c.isGroup), hasLength(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(app.store.controls.where((c) => !c.isGroup), hasLength(1));
    await command(LogicalKeyboardKey.keyZ);
    expect(app.store.controls.where((c) => !c.isGroup), hasLength(2));

    // while a text is being typed, the keys are the field's
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await command(LogicalKeyboardKey.keyE);
    expect(app.editing, isTrue);
    app.dispose(); // its timers end with it
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the inspector controls the name and OSC hierarchy separately', (
    tester,
  ) async {
    final app = AppState();
    final device = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    const path = '/ankle/left/x';
    app.devices.addPoint(device, OscPoint(path: path));
    final id = app.addParam(device, path);
    app.update(id, (c) => c.name = 'Position');

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          app: app,
          child: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 250,
                  height: 100,
                  child: ListenableBuilder(
                    listenable: app,
                    builder: (_, _) => ControlTile(
                      control: app.store.byId(id)!,
                      editing: true,
                      selected: true,
                    ),
                  ),
                ),
                Expanded(child: InspectorPanel(id: id)),
              ],
            ),
          ),
        ),
      ),
    );
    Finder title(String text) => find.descendant(
      of: find.byType(ControlTile),
      matching: find.text(text),
    );

    expect(title('Position'), findsOneWidget);
    expect(title('ankle/left'), findsOneWidget);
    await tester.tap(find.text('Show name'));
    await tester.pump();
    expect(title('Position'), findsNothing);
    expect(title('ankle/left'), findsOneWidget);
    await tester.tap(find.text('Show OSC hierarchy'));
    await tester.pump();
    expect(title('ankle/left'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });

  final mouse = TargetPlatformVariant.only(TargetPlatform.macOS);

  testWidgets('with a mouse: select, make one control, double click', (
    tester,
  ) async {
    final app = AppState();
    app.prefs.haptics = false;
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    app.devices.addPoint(id, OscPoint(path: '/a'));
    app.devices.addPoint(id, OscPoint(path: '/b'));
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: const MaterialApp(
          home: Scaffold(body: Explorer(draggable: true, dense: true)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    List<Control> widgets() =>
        app.store.controls.where((c) => !c.isGroup).toList();

    await tester.tap(find.text('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('b'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    expect(widgets(), isEmpty); // a click only selects

    await tester.tap(find.text('b'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A switch'));
    await tester.pumpAndSettle();
    expect(widgets().single.targets, hasLength(2));

    await tester.tap(find.text('a'));
    await tester.tap(find.text('a'));
    await tester.pump();
    expect(widgets(), hasLength(2));
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump(const Duration(seconds: 5));
  }, variant: mouse);

  testWidgets('a rectangle drawn with the mouse selects the tiles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = page()..setEditing(true);
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(body: PageCanvas(onInspect: (_) {})),
        ),
      ),
    );
    await tester.pump();
    final g = await tester.startGesture(
      const Offset(780, 700),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(const Offset(400, 300));
    await g.moveTo(const Offset(10, 5));
    await g.up();
    await tester.pump();
    expect(app.selected, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump(const Duration(seconds: 5));
  }, variant: mouse);

  testWidgets('the shortcuts work again after a click out of a text field', (
    tester,
  ) async {
    final app = page();
    await tester.pumpWidget(
      MaterialApp(
        home: PageShortcuts(
          app: app,
          onSidebar: () {},
          child: const Material(
            child: Column(children: [TextField(), SizedBox(height: 300)]),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.tapAt(const Offset(100, 250), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    expect(app.editing, isTrue);
    app.dispose();
    await tester.pump(const Duration(seconds: 5));
  }, variant: mouse);

  testWidgets('two fingers on a trackpad do not move a tile', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = page()..setEditing(true);
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(body: PageCanvas(onInspect: (_) {})),
        ),
      ),
    );
    await tester.pump();
    final tile = find.byType(ControlTile);
    final before = tester.getTopLeft(tile);
    final g = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    final at = tester.getCenter(tile);
    await g.panZoomStart(at);
    await g.panZoomUpdate(at, pan: const Offset(0, 60));
    await g.panZoomUpdate(at, pan: const Offset(200, 200));
    await g.panZoomEnd();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(tile).dx, before.dx);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump(const Duration(seconds: 5));
  }, variant: mouse);

  test('which platforms have a mouse and a keyboard', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(isComputer, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(isComputer, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
