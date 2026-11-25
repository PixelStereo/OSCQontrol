import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/ui/controls/sliders.dart';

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
}
