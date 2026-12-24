// The views that only show a number: meter, readout, lamp and graph. What a hand plays is in played.dart.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/control.dart';
import '../../core/mapping.dart';
import '../../state/engine.dart';
import '../theme.dart';
import 'painting.dart';

class ControlBodyArgs {
  const ControlBodyArgs(
    this.c,
    this.engine,
    this.accent,
    this.nums, {
    this.haptics = true,
    this.narrow = false,
  });

  final Control c;
  final Engine engine;
  final Color accent;
  final List<double> nums;
  final bool haptics;
  final bool
  narrow; // a tile too narrow for a header: the value is drawn on the widget

  bool get locked => c.readOnly || c.signal;
  bool get physical => c.moving;
  double get v => nums.isNotEmpty ? nums[0] : c.value;
}

// ---- views: they show a number and set nothing

class Meter extends StatefulWidget {
  const Meter({super.key, required this.args, required this.vertical});

  final ControlBodyArgs args;
  final bool vertical;

  @override
  State<Meter> createState() => _MeterState();
}

class _MeterState extends State<Meter> with SingleTickerProviderStateMixin {
  double _peak = 0, _p = 0;
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  double _level() {
    final c = widget.args.c;
    final span = c.max - c.min;
    return span == 0 ? 0 : clamp01((widget.args.v - c.min) / span);
  }

  void _tick(Duration t) {
    final dt = math.min(0.25, (t - _last).inMicroseconds / 1e6);
    _last = t;
    setState(() => _peak = math.max(_p, _peak - 0.6 * dt));
    if (_peak <= _p) _ticker.stop();
  }

  @override
  void initState() {
    super.initState();
    _p = _peak = _level();
  }

  @override
  void didUpdateWidget(Meter old) {
    super.didUpdateWidget(old);
    _p = _level();
    if (_p >= _peak) {
      _peak = _p;
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MeterPainter(_p, _peak, widget.args.accent, widget.vertical),
    child: const SizedBox.expand(),
  );
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.p, this.peak, this.accent, this.vertical);

  final double p, peak;
  final Color accent;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(r, fillPaint(K.panel2));
    canvas.save();
    canvas.clipRRect(r);
    final fill = vertical
        ? Rect.fromLTRB(0, size.height * (1 - p), size.width, size.height)
        : Rect.fromLTRB(0, 0, size.width * p, size.height);
    canvas.drawRect(
      fill,
      Paint()..shader = fillShader(Offset.zero & size, accent, vertical),
    );
    final pk = vertical
        ? [
            Offset(0, size.height * (1 - peak)),
            Offset(size.width, size.height * (1 - peak)),
          ]
        : [
            Offset(size.width * peak, 0),
            Offset(size.width * peak, size.height),
          ];
    canvas.drawLine(pk[0], pk[1], glowPaint(accent, 5, blur: 6));
    canvas.drawLine(
      pk[0],
      pk[1],
      strokePaint(accent, 2.5, cap: StrokeCap.butt),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MeterPainter o) =>
      o.p != p || o.peak != peak || o.accent != accent;
}

class Readout extends StatelessWidget {
  const Readout({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  Widget build(BuildContext context) {
    final c = args.c;
    final text = c.kind == ControlKind.choice
        ? (() {
            final i = args.v.round();
            return i >= 0 && i < c.choices.length ? c.choices[i] : '';
          })()
        : fmtValue(c, args.v);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, style: K.value(size: 30, color: args.accent)),
      ),
    );
  }
}

/// Lit while a switch is on; for a signal with no value, a flash each time one comes (the count of them changes).
class LedLamp extends StatefulWidget {
  const LedLamp({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<LedLamp> createState() => _LedLampState();
}

class _LedLampState extends State<LedLamp> {
  Timer? _off;
  late double _last;
  bool _flash = false;

  @override
  void initState() {
    super.initState();
    _last = widget.args.v;
  }

  @override
  void didUpdateWidget(LedLamp old) {
    super.didUpdateWidget(old);
    if (widget.args.c.kind != ControlKind.button || widget.args.v == _last) {
      return;
    }
    _last = widget.args.v;
    _flash = true;
    _off?.cancel();
    _off = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _flash = false);
    });
  }

  @override
  void dispose() {
    _off?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final on = args.c.kind == ControlKind.button ? _flash : args.v >= 0.5;
    return LayoutBuilder(
      builder: (context, box) {
        final d = math.max(
          10.0,
          math.min(34.0, math.min(box.maxWidth, box.maxHeight)),
        );
        return Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: d,
            height: d,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? args.accent : K.panel2,
              border: Border.all(color: K.line),
              boxShadow: on ? K.glow(args.accent, blur: 18) : null,
            ),
          ),
        );
      },
    );
  }
}

class GraphView extends StatefulWidget {
  const GraphView({super.key, required this.args});

  final ControlBodyArgs args;

  static final Map<int, List<double>> _history = {};

  @override
  State<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends State<GraphView> {
  Timer? _timer;

  List<double> get _hist =>
      GraphView._history.putIfAbsent(widget.args.c.id, () => []);

  double _level() {
    final c = widget.args.c;
    final span = c.max - c.min;
    return span == 0 ? 0 : clamp01((widget.args.v - c.min) / span);
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final h = _hist..add(_level());
      if (h.length > 120) h.removeAt(0);
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _GraphPainter(List.of(_hist), widget.args.accent),
    child: const SizedBox.expand(),
  );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.h, this.accent);

  final List<double> h;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(r, fillPaint(K.panel2));
    if (h.length < 2) return;
    final path = Path();
    for (var i = 0; i < h.length; i++) {
      final x = size.width * i / 119;
      final y = size.height - 3 - h[i] * (size.height - 6);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final area = Path.from(path)
      ..lineTo(size.width * (h.length - 1) / 119, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawPath(area, Paint()..color = accent.withValues(alpha: 0.12));
    canvas.drawPath(path, glowPaint(accent, 3, blur: 4, alpha: 0.5));
    canvas.drawPath(
      path,
      strokePaint(accent, 1.8)..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GraphPainter o) => true;
}
