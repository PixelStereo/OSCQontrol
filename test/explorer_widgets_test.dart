import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/scope.dart';

void main() {
  testWidgets('the explorer shows a working widget on each row, when asked', (
    tester,
  ) async {
    final app = AppState();
    app.prefs.haptics = false;
    app.store.addPage('Page');
    app.pageId = app.pages.first.id;
    await tester.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(
            // the width of the sidebar it sits in on a computer
            body: SizedBox(width: 340, child: Explorer()),
          ),
        ),
      ),
    );
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    app.devices.addPoint(id, OscPoint(path: '/master/level'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('master'));
    await tester.pump();

    Finder inline() => find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == 34 && w.width == double.infinity,
    );
    expect(inline(), findsNothing); // off by default

    await tester.tap(find.byIcon(Icons.widgets_outlined));
    await tester.pump();
    expect(app.prefs.explorerWidgets, isTrue);
    expect(inline(), findsOneWidget);

    // the widget is the explorer's own: it is not a control of the page
    expect(app.store.controls.where((c) => !c.isGroup), isEmpty);
    expect(app.inlineControl(id, '/master/level')!.id, lessThan(0));
    app.dispose();
  });
}
