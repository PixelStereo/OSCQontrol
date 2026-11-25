// Draws the app icon (the OSCQontrol dial) as a 1024 x 1024 image: flutter test tool/icon_gen_test.dart --update-goldens
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Icon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 512;
    canvas.scale(k);
    final bg = Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 512), [
        const Color(0xFF2A2E3A),
        const Color(0xFF14161C),
      ]);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 512, 512), bg);
    const c = Offset(256, 256);
    final rect = Rect.fromCircle(center: c, radius: 160);
    const start = 135 * math.pi / 180;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 30
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF3A3F4E);
    canvas.drawArc(rect, start, 270 * math.pi / 180, false, ring);
    final lit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 30
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        const Offset(0, 512),
        const Offset(512, 0),
        [const Color(0xFF3FA9FF), const Color(0xFF7FF0D4)],
      );
    canvas.drawArc(rect, start, 170 * math.pi / 180, false, lit);
    final needle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFF2F5FA);
    canvas.drawLine(c, const Offset(345, 129), needle);
    canvas.drawCircle(c, 30, Paint()..color = const Color(0xFFF2F5FA));
    canvas.drawCircle(c, 11, Paint()..color = const Color(0xFF14161C));
  }

  @override
  bool shouldRepaint(_Icon o) => false;
}

void main() {
  testWidgets('icon', (tester) async {
    tester.view.physicalSize = const Size(1024, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        child: SizedBox(
          width: 1024,
          height: 1024,
          child: CustomPaint(painter: _Icon()),
        ),
      ),
    );
    await expectLater(
      find.byType(RepaintBoundary).first,
      matchesGoldenFile('../assets/icon_1024.png'),
    );
  });
}
