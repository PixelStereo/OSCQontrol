import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/canvas.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:oscqontrol/ui/shell.dart';
import 'package:oscqontrol/ui/tile.dart';
import 'package:material_ui/material_ui.dart';

Future<AppState> page(WidgetTester tester, {required bool fit}) async {
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = AppState();
  addTearDown(app.dispose);
  app.prefs.haptics = false;
  app.prefs.fitPage = fit;
  final p = app.store.addPage('P');
  app.pageId = p;
  for (final (i, name) in ['A', 'B', 'C'].indexed) {
    app.store.add(
      Control(name: name)
        ..widget = 'slim'
        ..gw = 4
        ..gh = 2
        ..gx = i * 4
        ..gy = 0,
      page: p,
    );
  }
  app.store.changed();
  app.setEditing(false);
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

Rect tileRect(WidgetTester tester, String name) {
  final finder = find.byWidgetPredicate(
    (w) => w is ControlTile && w.control.name == name,
  );
  return tester.getRect(finder);
}

void main() {
  inspectorTest();
  for (final fit in [false, true]) {
    testWidgets('tiles keep their place when edit mode changes (fit: $fit)', (
      tester,
    ) async {
      final app = await page(tester, fit: fit);
      final play = {
        for (final n in ['A', 'B', 'C']) n: tileRect(tester, n),
      };

      app.setEditing(true);
      await tester.pump(const Duration(milliseconds: 300));
      for (final n in ['A', 'B', 'C']) {
        expect(tileRect(tester, n), play[n], reason: 'tile $n moved on edit');
      }

      app.setEditing(false);
      await tester.pump(const Duration(milliseconds: 300));
      for (final n in ['A', 'B', 'C']) {
        expect(tileRect(tester, n), play[n], reason: 'tile $n moved back');
      }
    });

    testWidgets('a selected tile keeps its place (fit: $fit)', (tester) async {
      final app = await page(tester, fit: fit);
      app.setEditing(true);
      await tester.pump(const Duration(milliseconds: 300));
      final before = {
        for (final n in ['A', 'B', 'C']) n: tileRect(tester, n),
      };

      final a = app.store.controls.firstWhere((c) => c.name == 'A');
      app.select(a.id);
      await tester.pump(const Duration(milliseconds: 300));
      for (final n in ['A', 'B', 'C']) {
        expect(
          tileRect(tester, n),
          before[n],
          reason: 'tile $n moved on select',
        );
      }
    });
  }
}

// The page keeps its tiles where they are when the inspector opens beside a selected tile in edit mode.
void inspectorTest() {
  testWidgets('the inspector does not move the tiles of the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = AppState();
    addTearDown(app.dispose);
    app.prefs.haptics = false;
    final p = app.store.addPage('P');
    app.pageId = p;
    for (final (i, name) in ['A', 'B', 'C'].indexed) {
      app.store.add(
        Control(name: name)
          ..widget = 'slim'
          ..gw = 4
          ..gh = 2
          ..gx = i * 4
          ..gy = 0,
        page: p,
      );
    }
    app.store.changed();
    app.setEditing(true);
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: const MaterialApp(home: HomeShell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final before = {
      for (final n in ['A', 'B', 'C']) n: tileRect(tester, n),
    };

    final a = app.store.controls.firstWhere((c) => c.name == 'A');
    app.select(a.id);
    await tester.pump(const Duration(milliseconds: 300));
    for (final n in ['A', 'B', 'C']) {
      expect(tileRect(tester, n), before[n], reason: 'tile $n moved');
    }
  });
}
