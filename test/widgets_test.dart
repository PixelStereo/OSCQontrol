import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/controls/sliders.dart';
import 'package:oscqontrol/ui/tile.dart';

void main() {
  testWidgets('a meter follows a value that goes up and down', (tester) async {
    final app = AppState();
    addTearDown(app.dispose);
    final c = Control()
      ..min = 0
      ..max = 1;
    var v = 0.2;
    late StateSetter set;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, s) {
            set = s;
            return SizedBox(
              width: 40,
              height: 200,
              child: Meter(
                args: ControlBodyArgs(c, app.engine, const Color(0xFF00FFFF), [
                  v,
                ]),
                vertical: true,
              ),
            );
          },
        ),
      ),
    );
    for (final x in [0.9, 0.3, 0.6, 0.1, 0.8, 0.0]) {
      set(() => v = x);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a text field is typed on a tap', (tester) async {
    final app = AppState();
    addTearDown(app.dispose);
    app.store.add(
      Control(kind: ControlKind.text, name: 'Title')..text = 'Before',
    );
    final c = app.store.controls.single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 40,
              child: ListenableBuilder(
                listenable: app.engine.notifierOf(c.id),
                builder: (context, _) => controlBody(
                  ControlBodyArgs(
                    c,
                    app.engine,
                    const Color(0xFF00FFFF),
                    app.engine.numbers(c),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Before'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'After');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(c.text, 'After');
    expect(find.text('After'), findsOneWidget);
  });

  testWidgets('a signal lamp flashes when a message comes', (tester) async {
    final app = AppState();
    addTearDown(app.dispose);
    final c = Control(kind: ControlKind.button)..signal = true;
    var count = 0.0;
    late StateSetter set;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, s) {
            set = s;
            return Center(
              child: SizedBox(
                width: 60,
                height: 60,
                child: controlBody(
                  ControlBodyArgs(c, app.engine, const Color(0xFF00FFFF), [
                    count,
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    );
    bool lit() =>
        (tester
                    .widget<AnimatedContainer>(find.byType(AnimatedContainer))
                    .decoration!
                as BoxDecoration)
            .color ==
        const Color(0xFF00FFFF);
    expect(lit(), isFalse);
    set(() => count = 1);
    await tester.pump();
    expect(lit(), isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(lit(), isFalse);
  });
}
