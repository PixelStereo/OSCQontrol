// The widgets of a number: the big fader (the whole tile is the fader), the slim fader, the encoder, the stepper,
// and the views that only show a number (meter, readout, graph).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/control.dart';
import '../../core/json.dart';
import '../../core/mapping.dart';
import '../../state/engine.dart';
import '../theme.dart';
import '../touch.dart';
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

/// Puts the control back to its default on a double tap.
void resetSlider(ControlBodyArgs a) {
  if (a.locked) return;
  a.engine.reset(a.c);
  if (a.c.boundParam.isEmpty) a.engine.set(a.c, a.c.def);
  if (a.haptics) K.bump();
}

// ---- the big fader: the whole tile, a finger anywhere puts the level there

class SlabFader extends StatefulWidget {
  const SlabFader({super.key, required this.args, required this.vertical});

  final ControlBodyArgs args;
  final bool vertical;

  @override
  State<SlabFader> createState() => _SlabFaderState();
}

class _SlabFaderState extends State<SlabFader> {
  double _pos = 0;
  int? _pointer;
  final _double = DoubleTap();
  int _lastZone = 0;

  ControlBodyArgs get a => widget.args;

  double _at(Offset p, Size s) => clamp01(
    widget.vertical
        ? 1 - p.dy / math.max(1, s.height)
        : p.dx / math.max(1, s.width),
  );

  void _apply(Offset p, Size s) {
    _pos = _at(p, s);
    final zone = _pos <= 0.001 ? -1 : (_pos >= 0.999 ? 1 : 0);
    if (zone != 0 && zone != _lastZone && a.haptics) K.tick();
    _lastZone = zone;
    a.engine.input(a.c, [fromPos(a.c, _pos)]);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = _pointer != null && !a.physical ? _pos : toPos(a.c, a.v);
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _double.down(p);
        a.engine.begin(a.c);
        _apply(p, s);
      },
      onMove: (id, p, s) {
        if (id != _pointer) return;
        _double.move(p);
        _apply(p, s);
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _apply(p, s);
        _pointer = null;
        _lastZone = 0;
        a.engine.end(a.c);
        if (_double.up(p)) resetSlider(a);
        setState(() {});
      },
      child: CustomPaint(
        painter: _SlabPainter(
          shown,
          a.accent,
          widget.vertical,
          a.locked,
          _pointer != null,
          a.narrow
              ? fmtValue(
                  a.c,
                  _pointer != null && !a.physical ? fromPos(a.c, _pos) : a.v,
                )
              : null,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SlabPainter extends CustomPainter {
  _SlabPainter(
    this.pos,
    this.accent,
    this.vertical,
    this.locked,
    this.active,
    this.text,
  );

  final String? text;
  final double pos;
  final Color accent;
  final bool vertical, locked, active;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(r, fillPaint(K.panel2));
    canvas.save();
    canvas.clipRRect(r);
    final p = clamp01(pos);
    final fill = vertical
        ? Rect.fromLTRB(0, size.height * (1 - p), size.width, size.height)
        : Rect.fromLTRB(0, 0, size.width * p, size.height);
    canvas.drawRect(
      fill,
      Paint()..shader = fillShader(Offset.zero & size, accent, vertical),
    );
    if (p > 0.003) {
      final edge = vertical
          ? [
              Offset(0, size.height * (1 - p)),
              Offset(size.width, size.height * (1 - p)),
            ]
          : [Offset(size.width * p, 0), Offset(size.width * p, size.height)];
      canvas.drawLine(
        edge[0],
        edge[1],
        glowPaint(accent, 6, blur: 7, alpha: active ? 0.95 : 0.7),
      );
      canvas.drawLine(
        edge[0],
        edge[1],
        strokePaint(accent, 3, cap: StrokeCap.butt),
      );
    }
    canvas.restore();
    if (text != null) {
      drawText(
        canvas,
        text!,
        Offset(size.width / 2, vertical ? size.height - 14 : size.height / 2),
        K.value(size: 11, color: const Color(0xCCFFFFFF)),
        maxWidth: size.width - 4,
      );
    }
  }

  @override
  bool shouldRepaint(_SlabPainter o) =>
      o.pos != pos ||
      o.accent != accent ||
      o.vertical != vertical ||
      o.active != active ||
      o.text != text;
}

// ---- the slim fader: a track and a cap

class SlimFader extends StatefulWidget {
  const SlimFader({super.key, required this.args, required this.vertical});

  final ControlBodyArgs args;
  final bool vertical;

  @override
  State<SlimFader> createState() => _SlimFaderState();
}

class _SlimFaderState extends State<SlimFader> {
  double _pos = 0;
  int? _pointer;
  final _double = DoubleTap();
  int _lastZone = 0;

  ControlBodyArgs get a => widget.args;

  static const _pad = 14.0;

  double _at(Offset p, Size s) {
    final len = (widget.vertical ? s.height : s.width) - 2 * _pad;
    final x = (widget.vertical ? s.height - p.dy : p.dx) - _pad;
    return clamp01(x / math.max(1, len));
  }

  void _apply(Offset p, Size s) {
    _pos = _at(p, s);
    final zone = _pos <= 0.001 ? -1 : (_pos >= 0.999 ? 1 : 0);
    if (zone != 0 && zone != _lastZone && a.haptics) K.tick();
    _lastZone = zone;
    a.engine.input(a.c, [fromPos(a.c, _pos)]);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = _pointer != null && !a.physical ? _pos : toPos(a.c, a.v);
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _double.down(p);
        a.engine.begin(a.c);
        _apply(p, s);
      },
      onMove: (id, p, s) {
        if (id != _pointer) return;
        _double.move(p);
        _apply(p, s);
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _apply(p, s);
        _pointer = null;
        _lastZone = 0;
        a.engine.end(a.c);
        if (_double.up(p)) resetSlider(a);
        setState(() {});
      },
      child: CustomPaint(
        painter: _ThinPainter(
          shown,
          a.accent,
          widget.vertical,
          _pointer != null,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ThinPainter extends CustomPainter {
  _ThinPainter(this.pos, this.accent, this.vertical, this.active);

  final double pos;
  final Color accent;
  final bool vertical, active;

  @override
  void paint(Canvas canvas, Size size) {
    final p = clamp01(pos);
    const pad = _SlimFaderState._pad;
    final a = vertical
        ? Offset(size.width / 2, size.height - pad)
        : Offset(pad, size.height / 2);
    final b = vertical
        ? Offset(size.width / 2, pad)
        : Offset(size.width - pad, size.height / 2);
    final cap = Offset.lerp(a, b, p)!;
    canvas.drawLine(a, b, strokePaint(K.panel3, 8));
    if (p > 0.002) {
      canvas.drawLine(a, cap, glowPaint(accent, 8, blur: 6, alpha: 0.6));
      canvas.drawLine(a, cap, strokePaint(accent, 8));
    }
    drawCap(canvas, cap, accent, radius: active ? 13 : 11, hot: active);
  }

  @override
  bool shouldRepaint(_ThinPainter o) =>
      o.pos != pos ||
      o.accent != accent ||
      o.vertical != vertical ||
      o.active != active;
}

// ---- the encoder

class Knob extends StatefulWidget {
  const Knob({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<Knob> createState() => _KnobState();
}

class _KnobState extends State<Knob> {
  double _pos = 0, _y0 = 0, _p0 = 0;
  int? _pointer;
  final _double = DoubleTap();
  int _lastZone = 0;

  ControlBodyArgs get a => widget.args;

  @override
  Widget build(BuildContext context) {
    final shown = _pointer != null && !a.physical ? _pos : toPos(a.c, a.v);
    final value = _pointer != null && !a.physical ? fromPos(a.c, _pos) : a.v;
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _double.down(p);
        _y0 = p.dy;
        _p0 = toPos(a.c, a.v);
        _pos = _p0;
        a.engine.begin(a.c);
        setState(() {});
      },
      onMove: (id, p, s) {
        if (id != _pointer) return;
        _double.move(p);
        _pos = clamp01(_p0 + (_y0 - p.dy) / 170);
        final zone = _pos <= 0.001 ? -1 : (_pos >= 0.999 ? 1 : 0);
        if (zone != 0 && zone != _lastZone && a.haptics) K.tick();
        _lastZone = zone;
        a.engine.input(a.c, [fromPos(a.c, _pos)]);
        setState(() {});
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _pointer = null;
        _lastZone = 0;
        a.engine.end(a.c);
        if (_double.up(p)) resetSlider(a);
        setState(() {});
      },
      child: CustomPaint(
        painter: _KnobPainter(
          shown,
          fmtValue(a.c, value),
          a.accent,
          _pointer != null,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _KnobPainter extends CustomPainter {
  _KnobPainter(this.pos, this.text, this.accent, this.active);

  final double pos;
  final String text;
  final Color accent;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final d = math.min(size.width, size.height);
    final c = Offset(size.width / 2, size.height / 2);
    final r = d * 0.38;
    final w = math.max(5.0, d * 0.08);
    final rect = Rect.fromCircle(center: c, radius: r);
    const start = 135 * math.pi / 180, sweep = 270 * math.pi / 180;
    canvas.drawArc(rect, start, sweep, false, strokePaint(K.panel3, w));
    final p = clamp01(pos);
    if (p > 0.004) {
      canvas.drawArc(
        rect,
        start,
        sweep * p,
        false,
        glowPaint(accent, w, blur: 5, alpha: active ? 0.9 : 0.6),
      );
      canvas.drawArc(rect, start, sweep * p, false, strokePaint(accent, w));
    }
    final a = 135 + 270 * p;
    canvas.drawLine(
      onCircle(c, r * 0.55, a),
      onCircle(c, r * 0.95, a),
      strokePaint(const Color(0xFFF2F2F5), math.max(3, w * 0.45)),
    );
    drawText(
      canvas,
      text,
      c.translate(0, d * 0.05),
      K.value(size: math.max(11, d * 0.17)),
      maxWidth: d * 0.8,
    );
  }

  @override
  bool shouldRepaint(_KnobPainter o) =>
      o.pos != pos ||
      o.text != text ||
      o.accent != accent ||
      o.active != active;
}

// ---- the stepper: − value +

class NumberStepper extends StatefulWidget {
  const NumberStepper({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<NumberStepper> createState() => _NumberStepperState();
}

class _NumberStepperState extends State<NumberStepper> {
  Timer? _repeat;

  ControlBodyArgs get a => widget.args;

  void _step(int d) {
    final c = a.c;
    final v = clampD(
      tidy(a.v + d * c.step),
      math.min(c.min, c.max),
      math.max(c.min, c.max),
    );
    a.engine.begin(c);
    a.engine.input(c, [v]);
    a.engine.end(c);
    if (a.haptics) K.tick();
  }

  void _hold(int d) {
    _step(d);
    _repeat?.cancel();
    _repeat = Timer(const Duration(milliseconds: 420), () {
      _repeat = Timer.periodic(
        const Duration(milliseconds: 70),
        (_) => _step(d),
      );
    });
  }

  void _release() {
    _repeat?.cancel();
    _repeat = null;
  }

  Future<void> _type() async {
    final c = a.c;
    final ctrl = TextEditingController(text: shortNumber(a.v));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c.name),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          onSubmitted: (s) =>
              Navigator.pop(ctx, double.tryParse(s.replaceAll(',', '.'))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              ctx,
              double.tryParse(ctrl.text.replaceAll(',', '.')),
            ),
            child: const Text('Set'),
          ),
        ],
      ),
    );
    if (v != null) {
      a.engine.set(
        c,
        clampD(v, math.min(c.min, c.max), math.max(c.min, c.max)),
      );
    }
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  Widget _btn(String label, int d) {
    return SizedBox(
      width: 46,
      height: 46,
      child: TouchSurface(
        enabled: !a.locked,
        onDown: (id, p, s) => _hold(d),
        onUp: (id, p, s) => _release(),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: K.panel2,
            shape: BoxShape.circle,
            border: Border.all(color: K.line),
          ),
          child: Center(
            child: Text(
              label,
              style: K.label(size: 24, weight: FontWeight.w400),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _btn('−', -1),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: a.locked ? null : _type,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                fmtValue(a.c, a.v),
                style: K.value(size: 26, color: a.accent),
              ),
            ),
          ),
        ),
        _btn('+', 1),
      ],
    );
  }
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
