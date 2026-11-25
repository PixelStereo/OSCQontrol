import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:oscqontrol/ui/tile.dart';
import 'package:material_ui/material_ui.dart';

Future<(AppState, Control)> show(
  WidgetTester tester,
  Control c, {
  double w = 300,
  double h = 200,
}) async {
  final app = AppState();
  addTearDown(app.dispose);
  app.prefs.haptics = false;
  c.gw = 6;
  c.gh = 3;
  app.store.add(c);
  await tester.pumpWidget(
    AppScope(
      app: app,
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: w,
              height: h,
              child: ControlTile(control: c, editing: false, selected: false),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (app, c);
}

void main() {
  testWidgets('a finger on a fader sets the value where it is', (tester) async {
    final (app, c) = await show(
      tester,
      Control(name: 'Level')
        ..widget = 'fader'
        ..min = 0
        ..max = 10
        ..step = 1,
    );
    final box = tester.getRect(find.byType(ControlTile));
    final g = await tester.startGesture(
      Offset(box.left + box.width * 0.5, box.center.dy),
    );
    await tester.pump();
    expect(app.engine.raw(c).first, inInclusiveRange(4, 6));
    await g.moveTo(Offset(box.right - 2, box.center.dy));
    await tester.pump();
    expect(app.engine.raw(c).first, 10);
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the knob turns with a vertical drag', (tester) async {
    final (app, c) = await show(tester, Control(name: 'Knob')..widget = 'knob');
    final centre = tester.getCenter(find.byType(ControlTile));
    final g = await tester.startGesture(centre);
    await g.moveBy(const Offset(0, -85));
    await tester.pump();
    expect(app.engine.raw(c).first, closeTo(0.5, 0.02));
    await g.up();
  });

  testWidgets('a switch flips, a choice picks', (tester) async {
    final (app, sw) = await show(
      tester,
      Control(kind: ControlKind.toggle, name: 'On'),
    );
    await tester.tapAt(tester.getCenter(find.byType(ControlTile)));
    await tester.pump();
    expect(app.engine.raw(sw).first, 1);
    await tester.tapAt(tester.getCenter(find.byType(ControlTile)));
    await tester.pump();
    expect(app.engine.raw(sw).first, 0);
  });

  testWidgets('a choice takes the button touched', (tester) async {
    final (app, c) = await show(
      tester,
      Control(kind: ControlKind.choice, name: 'Mode')
        ..choices = ['A', 'B', 'C'],
    );
    await tester.tap(find.text('C'));
    await tester.pump();
    expect(app.engine.raw(c).first, 2);
  });

  testWidgets('a hold button is down while the finger is', (tester) async {
    final (app, c) = await show(
      tester,
      Control(kind: ControlKind.button, name: 'Go'),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byType(ControlTile)),
    );
    await tester.pump();
    expect(app.engine.isPressed(c.id), isTrue);
    await g.up();
    await tester.pump();
    expect(app.engine.isPressed(c.id), isFalse);
  });

  testWidgets('a pad follows the finger on both axes', (tester) async {
    final (app, c) = await show(
      tester,
      Control(kind: ControlKind.pad, name: 'XY'),
      w: 300,
      h: 300,
    );
    final box = tester.getRect(find.byType(ControlTile));
    final g = await tester.startGesture(Offset(box.left + 40, box.bottom - 40));
    await tester.pump();
    final v = app.engine.raw(c);
    expect(v[0], lessThan(0.4));
    expect(v[1], lessThan(0.4));
    await g.moveTo(Offset(box.right - 20, box.top + 40));
    await tester.pump();
    final w = app.engine.raw(c);
    expect(w[0], greaterThan(0.7));
    expect(w[1], greaterThan(0.7));
    await g.up();
  });

  testWidgets('two fingers move two balls', (tester) async {
    final c = Control(kind: ControlKind.points, name: 'Balls')
      ..count = 2
      ..points = [
        [0.2, 0.2],
        [0.8, 0.8],
      ];
    final (app, _) = await show(tester, c, w: 300, h: 300);
    final box = tester.getRect(find.byType(ControlTile));
    final a = await tester.startGesture(Offset(box.left + 60, box.bottom - 60));
    final b = await tester.startGesture(Offset(box.right - 60, box.top + 60));
    await tester.pump();
    await a.moveBy(const Offset(40, -40));
    await b.moveBy(const Offset(-40, 40));
    await tester.pump();
    final v = app.engine.raw(c);
    expect(v[0], greaterThan(0.2));
    expect(v[2], lessThan(0.9));
    await a.up();
    await b.up();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe across the bars of a multi-slider', (tester) async {
    final c = Control(kind: ControlKind.multi, name: 'Bands')
      ..count = 4
      ..multi = [0, 0, 0, 0];
    final (app, _) = await show(tester, c, w: 300, h: 200);
    final box = tester.getRect(find.byType(ControlTile));
    final g = await tester.startGesture(Offset(box.left + 20, box.bottom - 20));
    await g.moveTo(Offset(box.right - 20, box.top + 40));
    await tester.pump();
    final v = app.engine.raw(c);
    expect(v.first, lessThan(0.3));
    expect(v.last, greaterThan(0.6));
    await g.up();
  });

  testWidgets('an envelope handle is dragged', (tester) async {
    final (app, c) = await show(
      tester,
      Control(kind: ControlKind.adsr, name: 'Env'),
      w: 400,
      h: 220,
    );
    expect(app.engine.raw(c).length, 4);
    final box = tester.getRect(find.byType(ControlTile));
    final g = await tester.startGesture(Offset(box.left + 120, box.top + 40));
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    await g.up();
    expect(tester.takeException(), isNull);
  });

  testWidgets('every widget of every kind draws without an error', (
    tester,
  ) async {
    for (final kind in ControlKind.values) {
      if (kind == ControlKind.group) continue;
      for (final w in Control.widgetChoices[kind] ?? const <String>[]) {
        final c = Control(kind: kind, name: '${kind.name} $w')
          ..widget = w
          ..choices = ['x', 'y']
          ..count = kind == ControlKind.points ? 3 : 6
          ..points = [
            [0.1, 0.1],
            [0.5, 0.5],
            [0.9, 0.9],
          ]
          ..multi = [0.1, 0.5, 0.9, 0.3, 0.2, 0.7];
        await show(tester, c);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: '$kind $w');
      }
    }
  });
}
