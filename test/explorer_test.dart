import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
}
