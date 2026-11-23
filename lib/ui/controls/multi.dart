// The widgets played with several fingers or several numbers at once: the XY pad, the pad of balls, the row of
// sliders and the envelope.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/json.dart';
import '../theme.dart';
import '../touch.dart';
import 'painting.dart';
import 'sliders.dart';

// ---- XY pad

class XyPad extends StatefulWidget {
  const XyPad({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<XyPad> createState() => _XyPadState();
}

class _XyPadState extends State<XyPad> {
  int? _pointer;
  Offset _unit = Offset.zero; // 0..1 on both axes, y up
  final _double = DoubleTap();

  ControlBodyArgs get a => widget.args;

  Offset _toUnit(Offset p, Size s) => Offset(
    clamp01(p.dx / math.max(1, s.width)),
    clamp01(1 - p.dy / math.max(1, s.height)),
  );

  void _apply(Offset p, Size s) {
    _unit = _toUnit(p, s);
    final c = a.c;
    final span = c.max - c.min;
    a.engine.input(c, [c.min + _unit.dx * span, c.min + _unit.dy * span]);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = a.c;
    final span = c.max - c.min;
    final x = a.nums.isNotEmpty ? a.nums[0] : c.value,
        y = a.nums.length > 1 ? a.nums[1] : c.value2;
    final live = Offset(
      span == 0 ? 0 : clamp01((x - c.min) / span),
      span == 0 ? 0 : clamp01((y - c.min) / span),
    );
    final shown = _pointer != null && !a.physical ? _unit : live;
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _double.down(p);
        a.engine.begin(c);
        _apply(p, s);
        if (a.haptics) K.tick();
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
        a.engine.end(c);
        if (_double.up(p)) {
          a.engine.reset(c);
          if (c.boundParam.isEmpty) a.engine.input(c, [c.def, c.def]);
        }
        setState(() {});
      },
      child: CustomPaint(
        painter: _PadPainter(shown, a.accent, _pointer != null),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.unit, this.accent, this.active);

  final Offset unit;
  final Color accent;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(r, fillPaint(K.panel2));
    canvas.save();
    canvas.clipRRect(r);
    final grid = strokePaint(const Color(0xFF34343D), 1, cap: StrokeCap.butt);
    for (var i = 1; i < 4; i++) {
      final f = i / 4;
      canvas.drawLine(
        Offset(size.width * f, 0),
        Offset(size.width * f, size.height),
        i == 2
            ? grid
            : (strokePaint(const Color(0xFF2B2B33), 1, cap: StrokeCap.butt)),
      );
      canvas.drawLine(
        Offset(0, size.height * f),
        Offset(size.width, size.height * f),
        i == 2
            ? grid
            : (strokePaint(const Color(0xFF2B2B33), 1, cap: StrokeCap.butt)),
      );
    }
    final at = Offset(unit.dx * size.width, (1 - unit.dy) * size.height);
    final cross = strokePaint(
      accent.withValues(alpha: active ? 0.55 : 0.3),
      1,
      cap: StrokeCap.butt,
    );
    canvas.drawLine(Offset(at.dx, 0), Offset(at.dx, size.height), cross);
    canvas.drawLine(Offset(0, at.dy), Offset(size.width, at.dy), cross);
    canvas.restore();
    drawCap(canvas, at, accent, radius: active ? 15 : 13, ring: 4, hot: active);
  }

  @override
  bool shouldRepaint(_PadPainter o) =>
      o.unit != unit || o.accent != accent || o.active != active;
}

// ---- a pad of balls: every finger takes the nearest free ball and moves it

class PointsPad extends StatefulWidget {
  const PointsPad({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<PointsPad> createState() => _PointsPadState();
}

class _PointsPadState extends State<PointsPad> {
  final Map<int, int> _held = {}; // pointer -> ball
  final Map<int, Offset> _local =
      {}; // ball -> unit position (y up), while the hand is on it

  ControlBodyArgs get a => widget.args;

  Offset _toUnit(Offset p, Size s) => Offset(
    clamp01(p.dx / math.max(1, s.width)),
    clamp01(1 - p.dy / math.max(1, s.height)),
  );

  Offset _unitOf(int i, List<double> nums) {
    final r = a.c.pointRange(i);
    final x = 2 * i < nums.length ? nums[2 * i] : (r[0] + r[1]) / 2,
        y = 2 * i + 1 < nums.length ? nums[2 * i + 1] : (r[2] + r[3]) / 2;
    return Offset(
      clamp01((x - r[0]) / (r[1] - r[0])),
      clamp01((y - r[2]) / (r[3] - r[2])),
    );
  }

  void _put(int pointer, Offset p, Size s) {
    final i = _held[pointer];
    if (i == null) return;
    final u = _toUnit(p, s);
    _local[i] = u;
    final r = a.c.pointRange(i);
    final nums = List<double>.of(a.engine.numbers(a.c));
    while (nums.length < a.c.count * 2) {
      nums.add(0);
    }
    nums[2 * i] = tidy(r[0] + u.dx * (r[1] - r[0]), 4);
    nums[2 * i + 1] = tidy(r[2] + u.dy * (r[3] - r[2]), 4);
    a.engine.input(a.c, nums, ball: i);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = a.c;
    final n = c.count;
    final balls = <_Ball>[
      for (var i = 0; i < n; i++)
        _Ball(
          i,
          _held.containsValue(i) && !c.physicsOf(i).on
              ? (_local[i] ?? _unitOf(i, a.nums))
              : _unitOf(i, a.nums),
          i < c.balls.length && c.balls[i].accent.isNotEmpty
              ? K.hex(c.balls[i].accent)
              : hueColor(i),
          _held.containsValue(i),
        ),
    ];
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        final f = _toUnit(p, s);
        var best = -1;
        var bd = double.infinity;
        for (var i = 0; i < n; i++) {
          if (_held.containsValue(i)) continue;
          final u = _unitOf(i, a.engine.numbers(c));
          final d = (u - f).distanceSquared;
          if (d < bd) {
            bd = d;
            best = i;
          }
        }
        if (best < 0) return;
        if (_held.isEmpty) a.engine.begin(c);
        _held[id] = best;
        if (a.haptics) K.tick();
        _put(id, p, s);
      },
      onMove: _put,
      onUp: (id, p, s) {
        final i = _held[id];
        if (i == null) return;
        _put(id, p, s);
        _held.remove(id);
        _local.remove(i);
        a.engine.end(c, ball: i);
        setState(() {});
      },
      child: CustomPaint(
        painter: _BallsPainter(balls),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Ball {
  const _Ball(this.i, this.unit, this.color, this.hot);
  final int i;
  final Offset unit;
  final Color color;
  final bool hot;
}

class _BallsPainter extends CustomPainter {
  _BallsPainter(this.balls);

  final List<_Ball> balls;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(r, fillPaint(K.panel2));
    canvas.save();
    canvas.clipRRect(r);
    final grid = strokePaint(const Color(0xFF34343D), 1, cap: StrokeCap.butt);
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      grid,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      grid,
    );
    canvas.restore();
    for (final b in balls) {
      final at = Offset(b.unit.dx * size.width, (1 - b.unit.dy) * size.height);
      drawCap(
        canvas,
        at,
        b.color,
        radius: b.hot ? 15 : 13,
        ring: 4,
        hot: b.hot,
      );
      drawText(
        canvas,
        '${b.i + 1}',
        at,
        const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF14141A),
          decoration: TextDecoration.none,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_BallsPainter o) => true;
}

// ---- a row of sliders

class MultiSlider extends StatefulWidget {
  const MultiSlider({super.key, required this.args, required this.horizontal});

  final ControlBodyArgs args;
  final bool horizontal;

  @override
  State<MultiSlider> createState() => _MultiSliderState();
}

class _MultiSliderState extends State<MultiSlider> {
  int? _pointer;
  int _last = -1;
  double _lastF = 0;
  List<double>? _local;

  ControlBodyArgs get a => widget.args;

  double _snap(double f) {
    final c = a.c;
    final st = c.step <= 0 ? 0.01 : c.step;
    final span = c.max - c.min;
    final v = ((c.min + f * span - c.min) / st).roundToDouble() * st + c.min;
    return clampD(tidy(v), math.min(c.min, c.max), math.max(c.min, c.max));
  }

  void _put(Offset p, Size s) {
    final c = a.c;
    final n = c.count;
    final h = widget.horizontal;
    final i = (((h ? p.dy / s.height : p.dx / s.width)) * n).floor().clamp(
      0,
      n - 1,
    );
    final f = clamp01(h ? p.dx / s.width : 1 - p.dy / s.height);
    final from = _last < 0 ? i : _last;
    final lo = math.min(from, i), hi = math.max(from, i);
    final w = List<double>.of(_local ?? a.nums);
    while (w.length < n) {
      w.add(c.min);
    }
    for (var k = lo; k <= hi; k++) {
      w[k] = _snap(
        hi == lo
            ? f
            : _lastF +
                  (f - _lastF) * ((k - from) / (i - from == 0 ? 1 : i - from)),
      );
    }
    _last = i;
    _lastF = f;
    _local = w;
    a.engine.input(c, List.of(w));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = a.c;
    final vals = _pointer != null && !a.physical ? (_local ?? a.nums) : a.nums;
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _last = -1;
        _local = List.of(a.nums);
        a.engine.begin(c);
        _put(p, s);
      },
      onMove: (id, p, s) {
        if (id == _pointer) _put(p, s);
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _put(p, s);
        _pointer = null;
        _local = null;
        a.engine.end(c);
        setState(() {});
      },
      child: CustomPaint(
        painter: _MultiPainter(
          List.of(vals),
          c.min,
          c.max,
          c.count,
          a.accent,
          widget.horizontal,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MultiPainter extends CustomPainter {
  _MultiPainter(
    this.v,
    this.min,
    this.max,
    this.n,
    this.accent,
    this.horizontal,
  );

  final List<double> v;
  final double min, max;
  final int n;
  final Color accent;
  final bool horizontal;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 3.0;
    final len = horizontal ? size.height : size.width;
    final bar = (len - gap * (n - 1)) / n;
    for (var i = 0; i < n; i++) {
      final f = clamp01(
        i < v.length && max != min ? (v[i] - min) / (max - min) : 0,
      );
      final r = horizontal
          ? Rect.fromLTWH(0, i * (bar + gap), size.width, bar)
          : Rect.fromLTWH(i * (bar + gap), 0, bar, size.height);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
      canvas.drawRRect(rr, fillPaint(K.panel2));
      canvas.save();
      canvas.clipRRect(rr);
      final fill = horizontal
          ? Rect.fromLTRB(r.left, r.top, r.left + r.width * f, r.bottom)
          : Rect.fromLTRB(r.left, r.bottom - r.height * f, r.right, r.bottom);
      canvas.drawRect(
        fill,
        Paint()..shader = fillShader(r, accent, !horizontal),
      );
      if (f > 0.01) {
        final e = horizontal
            ? [
                Offset(r.left + r.width * f, r.top),
                Offset(r.left + r.width * f, r.bottom),
              ]
            : [
                Offset(r.left, r.bottom - r.height * f),
                Offset(r.right, r.bottom - r.height * f),
              ];
        canvas.drawLine(e[0], e[1], glowPaint(accent, 5, blur: 5, alpha: 0.7));
        canvas.drawLine(
          e[0],
          e[1],
          strokePaint(accent, 2.5, cap: StrokeCap.butt),
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_MultiPainter o) => true;
}

// ---- an envelope: attack, decay, sustain and release, each by its own handle

class AdsrEditor extends StatefulWidget {
  const AdsrEditor({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  State<AdsrEditor> createState() => _AdsrEditorState();
}

class _AdsrEditorState extends State<AdsrEditor> {
  int? _pointer;
  int _grab = -1;
  List<double>? _local;

  ControlBodyArgs get a => widget.args;

  static const slot = 0.28, hold = 0.72, pad = 16.0;

  List<Offset> _handles(Size s, List<double> v) {
    final w = s.width - 2 * pad,
        h = s.height - 2 * pad - 20,
        m = a.c.max <= 0 ? 2 : a.c.max;
    double x(double f) => pad + w * f;
    double y(double l) => pad + h * (1 - l);
    return [
      Offset(x(slot * math.min(1, v[0] / m)), y(1)),
      Offset(x(slot + slot * math.min(1, v[1] / m)), y(v[2])),
      Offset(x(hold), y(v[2])),
      Offset(x(hold + slot * math.min(1, v[3] / m)), y(0)),
    ];
  }

  void _apply(Offset p, Size s) {
    final v = List<double>.of(_local ?? a.nums);
    final w = s.width - 2 * pad,
        h = s.height - 2 * pad - 20,
        m = a.c.max <= 0 ? 2 : a.c.max;
    final x = p.dx - pad, y = p.dy - pad;
    double f(double q) => clamp01(q) * m;
    switch (_grab) {
      case 0:
        v[0] = f(x / (w * slot));
      case 1:
        v[1] = f((x - w * slot) / (w * slot));
      case 2:
        v[2] = clamp01(1 - y / h);
      case 3:
        v[3] = f((x - w * hold) / (w * slot));
    }
    for (var i = 0; i < 4; i++) {
      v[i] = tidy(v[i], 3);
    }
    _local = v;
    a.engine.input(a.c, v);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final v = _pointer != null ? (_local ?? a.nums) : a.nums;
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        final hs = _handles(s, a.nums);
        var best = double.infinity;
        var grab = -1;
        for (var i = 0; i < 4; i++) {
          final d = (hs[i] - p).distance;
          if (d < best) {
            best = d;
            grab = i;
          }
        }
        if (best > 48) return;
        _pointer = id;
        _grab = grab;
        _local = List.of(a.nums);
        a.engine.begin(a.c);
        K.tick();
        _apply(p, s);
      },
      onMove: (id, p, s) {
        if (id == _pointer) _apply(p, s);
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _pointer = null;
        _grab = -1;
        _local = null;
        a.engine.end(a.c);
        setState(() {});
      },
      child: CustomPaint(
        painter: _AdsrPainter(
          List.of(v),
          a.c.max <= 0 ? 2 : a.c.max,
          a.accent,
          _grab,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _AdsrPainter extends CustomPainter {
  _AdsrPainter(this.v, this.m, this.accent, this.grab);

  final List<double> v;
  final double m;
  final Color accent;
  final int grab;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = _AdsrEditorState.pad;
    final w = size.width - 2 * pad, h = size.height - 2 * pad - 20;
    double x(double f) => pad + w * f;
    double y(double l) => pad + h * (1 - l);
    final pts = [
      Offset(x(_AdsrEditorState.slot * math.min(1, v[0] / m)), y(1)),
      Offset(
        x(
          _AdsrEditorState.slot + _AdsrEditorState.slot * math.min(1, v[1] / m),
        ),
        y(v[2]),
      ),
      Offset(x(_AdsrEditorState.hold), y(v[2])),
      Offset(
        x(
          _AdsrEditorState.hold + _AdsrEditorState.slot * math.min(1, v[3] / m),
        ),
        y(0),
      ),
    ];
    final base = Offset(pad, y(0));
    final line = Path()..moveTo(base.dx, base.dy);
    for (final p in pts) {
      line.lineTo(p.dx, p.dy);
    }
    final area = Path.from(line)
      ..lineTo(pts.last.dx, base.dy)
      ..close();
    canvas.drawPath(area, Paint()..color = accent.withValues(alpha: 0.14));
    canvas.drawPath(line, glowPaint(accent, 4, blur: 5, alpha: 0.6));
    canvas.drawPath(
      line,
      strokePaint(accent, 3)..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < 4; i++) {
      drawCap(canvas, pts[i], accent, radius: 9, ring: 3, hot: i == grab);
    }
    final text =
        'A ${v[0].toStringAsFixed(2)} s   D ${v[1].toStringAsFixed(2)} s   S ${v[2].toStringAsFixed(2)}   R ${v[3].toStringAsFixed(2)} s';
    drawText(
      canvas,
      text,
      Offset(size.width / 2, size.height - 10),
      K.caption(size: 12),
    );
  }

  @override
  bool shouldRepaint(_AdsrPainter o) => true;
}
