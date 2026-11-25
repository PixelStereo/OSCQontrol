import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/canvas.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:oscqontrol/ui/tile.dart';
import 'package:material_ui/material_ui.dart';

Future<AppState> page(
  WidgetTester tester, {
  bool editing = true,
  bool fit = false,
}) async {
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = AppState();
  addTearDown(app.dispose);
  app.prefs.haptics = false;
  app.prefs.fitPage = fit;
  final p = app.store.addPage('P');
  app.pageId = p;
  for (final (i, name) in ['A', 'B'].indexed) {
    app.store.add(
      Control(name: name)
        ..widget = 'slim'
        ..gw = 4
        ..gh = 2
        ..gx = i * 6
        ..gy = 0,
      page: p,
    );
  }
  app.store.changed();
  app.setEditing(editing);
  await tester.pumpWidget(
    AppScope(
      app: app,
      child: MaterialApp(
        home: Scaffold(body: PageCanvas(onInspect: (_) {})),
      ),
    ),
  );
  await tester.pump();
  return app;
}

void main() {
  testWidgets('a tile is moved by a long press and a drag', (tester) async {
    final app = await page(tester);
    final a = app.store.controls.firstWhere((c) => c.name == 'A');
    final before = (a.gx, a.gy);
    final tile = find.byType(ControlTile).first;
    final g = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(const Duration(milliseconds: 700)); // the long press
    await g.moveBy(const Offset(0, 160));
    await tester.pump();
    await g.moveBy(const Offset(120, 0));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect((a.gx, a.gy), isNot(before));
    expect(a.gy, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a selected tile is moved by a drag, at once', (tester) async {
    final app = await page(tester);
    final a = app.store.controls.firstWhere((c) => c.name == 'A');
    app.select(a.id);
    await tester.pump();
    final y0 = a.gy;
    final g = await tester.startGesture(
      tester.getCenter(find.byType(ControlTile).first),
    );
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(a.gy, greaterThan(y0));
  });

  testWidgets('fit squeezes a tall page but never makes the tiles bigger', (
    tester,
  ) async {
    final normal = await page(tester);
    final h0 = tester.getSize(find.byType(ControlTile).first).height;
    normal.setEditing(false);
    await tester.pump();
    final h1 = tester.getSize(find.byType(ControlTile).first).height;
    expect(h1, h0); // not editing, fit off: the same size
    normal.prefs.fitPage = true;
    normal.setPrefs(normal.prefs);
    await tester.pump();
    final h2 = tester.getSize(find.byType(ControlTile).first).height;
    expect(
      h2,
      lessThanOrEqualTo(h0),
    ); // two rows on a tall screen: it stays as it is
    expect(h2, h0);
  });
}
