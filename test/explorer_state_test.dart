import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oscqontrol/core/tree.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/ui/explorer.dart';
import 'package:oscqontrol/ui/scope.dart';

Widget _host(AppState app, {required bool open}) => AppScope(
  app: app,
  child: MaterialApp(
    home: Scaffold(body: open ? const Explorer() : const SizedBox.shrink()),
  ),
);

void main() {
  test('a node with a type and children is a parameter and is listed', () {
    final t = RemoteTree()
      ..load({
        'FULL_PATH': '/',
        'CONTENTS': {
          'tint': {
            'FULL_PATH': '/tint',
            'TYPE': 'f',
            'ACCESS': 3,
            'VALUE': [0.0],
            'CONTENTS': {
              'enable': {'FULL_PATH': '/tint/enable', 'TYPE': 'T', 'ACCESS': 3},
            },
          },
        },
      });
    expect(t.find('/tint')!.isParam, isTrue);
    expect(t.find('/tint')!.isContainer, isTrue);
    expect(t.leaves().map((n) => n.path), ['/tint', '/tint/enable']);
  });

  testWidgets('the explorer comes back as it was left, and folds all at once', (
    tester,
  ) async {
    final app = AppState();
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    app.devices.addPoint(id, OscPoint(path: '/master/level'));
    app.devices.addPoint(id, OscPoint(path: '/master/blackout', type: 'T'));
    await tester.pumpWidget(_host(app, open: true));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('master'));
    await tester.pump();
    expect(find.text('level'), findsOneWidget);

    // closed, then opened again: still unfolded
    await tester.pumpWidget(_host(app, open: false));
    await tester.pumpWidget(_host(app, open: true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('level'), findsOneWidget);

    // fold all: the device is folded too, and stays so
    await tester.tap(find.byIcon(Icons.unfold_less_rounded));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('master'), findsNothing);
    expect(find.text('Plain'), findsOneWidget);
    await tester.pumpWidget(_host(app, open: false));
    await tester.pumpWidget(_host(app, open: true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('master'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
}
