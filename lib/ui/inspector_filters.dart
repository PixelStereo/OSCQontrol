// The parts of the inspector that are lists of things: the filters of a tile, its physics, the parameters a macro
// sends to, and the balls of a pad.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pxs_flutter/pxs_flutter.dart' show PxsPhysics;

import '../core/control.dart';
import '../core/filters.dart';
import '../core/json.dart';
import '../core/mapping.dart';
import '../state/app_state.dart';
import 'fields.dart';
import 'inspector.dart';
import 'theme.dart';
import 'touch.dart';

// ---- physics

Widget physicsFields(
  Physics p,
  void Function(void Function(Physics)) edit, {
  bool compact = false,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChipRow<int>(
        label: compact ? null : 'Motion',
        options: const [
          (Physics.none, 'None'),
          (Physics.interpolate, 'Interpolate'),
          (Physics.massSpring, 'Mass-Spring'),
        ],
        selected: p.mode,
        onSelected: (m) => edit((x) => x.mode = m),
      ),
      if (p.mode == Physics.interpolate)
        SliderRow(
          label: 'Speed',
          value: p.rate,
          min: PxsPhysics.rateMin,
          max: PxsPhysics.rateMax,
          format: (v) => '${v.toStringAsFixed(1)} /s',
          onChanged: (v) => edit((x) => x.rate = tidy(v, 1)),
        ),
      if (p.mode == Physics.massSpring) ...[
        SliderRow(
          label: 'Attraction to the finger',
          value: p.attraction,
          min: 0,
          max: PxsPhysics.attractionMax,
          format: (v) => v.round().toString(),
          onChanged: (v) => edit((x) => x.attraction = v.roundToDouble()),
        ),
        SliderRow(
          label: 'Tension (pulls back to where the finger was)',
          value: p.tension,
          min: 0,
          max: PxsPhysics.tensionMax,
          format: (v) => v.round() == 0 ? 'Thrown' : v.round().toString(),
          onChanged: (v) => edit((x) => x.tension = v.roundToDouble()),
        ),
        SliderRow(
          label: 'Friction',
          value: p.friction,
          min: 0,
          max: PxsPhysics.frictionMax,
          format: (v) => v.toStringAsFixed(1),
          onChanged: (v) => edit((x) => x.friction = tidy(v, 1)),
        ),
        SliderRow(
          label: 'Wall bounce',
          value: p.wall,
          min: 0,
          max: PxsPhysics.wallMax,
          format: (v) => v.toStringAsFixed(2),
          onChanged: (v) => edit((x) => x.wall = tidy(v, 2)),
        ),
      ],
      if (p.on)
        SwitchRow(
          label: 'Goes back to its default when let go',
          value: p.home,
          onChanged: (v) => edit((x) => x.home = v),
        ),
    ],
  );
}

class PhysicsSection extends StatelessWidget {
  const PhysicsSection({super.key, required this.app, required this.c});

  final AppState app;
  final Control c;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Physics',
      footer: c.kind == ControlKind.points
          ? 'For all the balls. A ball can have its own below.'
          : 'Interpolate glides to the hand. Mass-Spring throws the value and lets it bounce.',
      children: [
        physicsFields(
          c.physics,
          (f) => app.update(c.id, (x) => f(x.physics), coalesce: 'phys'),
        ),
      ],
    );
  }
}

// ---- filters

class FiltersSection extends StatefulWidget {
  const FiltersSection({super.key, required this.app, required this.c});

  final AppState app;
  final Control c;

  @override
  State<FiltersSection> createState() => _FiltersSectionState();
}

class _FiltersSectionState extends State<FiltersSection> {
  Timer? _timer;
  AppState get app => widget.app;
  Control get c => widget.c;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (mounted && c.filters.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _edit(int i, void Function(FilterStage s) f, {String key = ''}) {
    app.update(c.id, (x) {
      final s = FilterStage.fromJson(x.filters[i]);
      if (s == null) return;
      f(s);
      x.filters[i] = s.toJson();
    }, coalesce: key.isEmpty ? '' : 'f$i$key');
  }

  Future<void> _add() async {
    final kind = await showModalBottomSheet<FilterKind>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final g in const [
            'Smoothing',
            'Shape',
            'Timing',
            'Trigger',
          ]) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text(
                g.toUpperCase(),
                style: K.caption(size: 11).copyWith(letterSpacing: 1),
              ),
            ),
            for (final k in FilterKind.values.where((k) => k.group == g))
              ListTile(
                title: Text(k.title),
                subtitle: Text(k.about),
                onTap: () => Navigator.pop(ctx, k),
              ),
          ],
        ],
      ),
    );
    if (kind == null) return;
    app.update(c.id, (x) => x.filters.add(FilterStage(kind).toJson()));
  }

  @override
  Widget build(BuildContext context) {
    final trace = app.engine.filters.trace(c.id);
    return SectionCard(
      title: 'Filters',
      footer: 'What this tile sends goes through its filters, in order.',
      trailing: c.filters.length < kFiltersMax
          ? KButton(
              icon: Icons.add_rounded,
              label: 'Add',
              size: 32,
              onTap: _add,
            )
          : null,
      children: [
        if (c.filters.isEmpty)
          Text(
            'None: the value goes out as it is.',
            style: K.label(size: 14, color: K.dim, weight: FontWeight.w400),
          ),
        for (var i = 0; i < c.filters.length; i++) _stage(i, trace),
      ],
    );
  }

  Widget _stage(int i, (double, List<double>)? trace) {
    final s = FilterStage.fromJson(c.filters[i]);
    if (s == null) return const SizedBox.shrink();
    final settings = filterSettings(s.kind);
    final out = trace != null && i < trace.$2.length ? trace.$2[i] : null;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
      decoration: BoxDecoration(
        color: K.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: s.enabled ? K.line : K.line.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Switch(
                value: s.enabled,
                onChanged: (v) => _edit(i, (x) => x.enabled = v),
              ),
              Expanded(
                child: Text(
                  s.kind.title,
                  style: K.label(size: 15, color: s.enabled ? K.text : K.dim),
                ),
              ),
              if (out != null && s.enabled)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    out.toStringAsFixed(2),
                    style: K.value(size: 12, color: K.acc),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.arrow_upward_rounded,
                  size: 18,
                  color: K.dim,
                ),
                onPressed: i > 0
                    ? () => app.update(
                        c.id,
                        (x) => x.filters.insert(i - 1, x.filters.removeAt(i)),
                      )
                    : null,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.arrow_downward_rounded,
                  size: 18,
                  color: K.dim,
                ),
                onPressed: i < c.filters.length - 1
                    ? () => app.update(
                        c.id,
                        (x) => x.filters.insert(i + 1, x.filters.removeAt(i)),
                      )
                    : null,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18, color: K.dim),
                onPressed: () => app.update(c.id, (x) => x.filters.removeAt(i)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 2),
            child: Text(s.kind.about, style: K.caption(size: 12)),
          ),
          if (s.enabled) ...[
            if (s.kind == FilterKind.math)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: ChipRow<MathOp>(
                  options: [for (final o in MathOp.values) (o, o.title)],
                  selected: s.op,
                  onSelected: (o) => _edit(i, (x) => x.op = o),
                ),
              ),
            for (var k = 0; k < settings.length; k++)
              if (!(s.kind == FilterKind.math && !s.op.usesValue))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: SliderRow(
                    label: settings[k].name,
                    value: s.getSetting(k),
                    min: settings[k].min,
                    max: settings[k].max,
                    format: (v) => '${shortNumber(v)}${settings[k].suffix}',
                    onChanged: (v) => _edit(
                      i,
                      (x) => x.setSetting(
                        k,
                        clampD(tidy(v, 3), settings[k].min, settings[k].max),
                      ),
                      key: 's$k',
                    ),
                  ),
                ),
            if (s.kind == FilterKind.curve)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: CurveEditor(
                  keys: s.curve,
                  onChanged: (keys) =>
                      _edit(i, (x) => x.curve = keys, key: 'curve'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ---- a curve drawn with a few keys

class CurveEditor extends StatefulWidget {
  const CurveEditor({super.key, required this.keys, required this.onChanged});

  final List<AnimKey> keys;
  final ValueChanged<List<AnimKey>> onChanged;

  @override
  State<CurveEditor> createState() => _CurveEditorState();
}

class _CurveEditorState extends State<CurveEditor> {
  int _sel = -1, _grab = -1;
  final _double = DoubleTap();

  List<AnimKey> get keys => widget.keys;

  Offset _toPt(AnimKey k, Size s) =>
      Offset(k.t * s.width, (1 - clampD(k.v, 0, 1)) * s.height);

  void _move(Offset p, Size s) {
    if (_grab < 0 || _grab >= keys.length) return;
    final ks = [for (final k in keys) k.clone()];
    final k = ks[_grab];
    k.v = tidy(clampD(1 - p.dy / s.height, 0, 1), 3);
    if (_grab > 0 && _grab < ks.length - 1) {
      final lo = ks[_grab - 1].t + 0.01, hi = ks[_grab + 1].t - 0.01;
      k.t = tidy(clampD(p.dx / s.width, lo, hi), 3);
    }
    widget.onChanged(ks);
  }

  @override
  Widget build(BuildContext context) {
    final presets = curvePresets();
    const curveNames = [
      'Linear',
      'Ease in',
      'Ease out',
      'In-out',
      'Cubic in',
      'Cubic out',
    ];
    final sel = _sel >= 0 && _sel < keys.length - 1 ? keys[_sel] : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 200,
          child: TouchSurface(
            onDown: (id, p, s) {
              _double.down(p);
              var best = 28.0;
              _grab = -1;
              for (var i = 0; i < keys.length; i++) {
                final d = (_toPt(keys[i], s) - p).distance;
                if (d < best) {
                  best = d;
                  _grab = i;
                }
              }
              if (_grab < 0) {
                // an empty place: a key is added
                final ks = [for (final k in keys) k.clone()];
                final nk = AnimKey(
                  t: tidy(clampD(p.dx / s.width, 0.01, 0.99), 3),
                  v: tidy(clampD(1 - p.dy / s.height, 0, 1), 3),
                );
                ks
                  ..add(nk)
                  ..sort((a, b) => a.t.compareTo(b.t));
                _grab = ks.indexOf(nk);
                widget.onChanged(ks);
              }
              setState(() => _sel = _grab);
            },
            onMove: (id, p, s) {
              _double.move(p);
              _move(p, s);
            },
            onUp: (id, p, s) {
              if (_double.up(p) && _grab > 0 && _grab < keys.length - 1) {
                final ks = [for (final k in keys) k.clone()]..removeAt(_grab);
                widget.onChanged(ks);
                setState(() => _sel = -1);
              }
              _grab = -1;
            },
            child: CustomPaint(
              painter: _CurvePainter(keys, _sel),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Drag a point. Touch an empty place to add one, double-tap a point to remove it.',
          style: K.caption(size: 11.5),
        ),
        if (sel != null) ...[
          const SizedBox(height: 8),
          ChipRow<int>(
            label: 'From the selected point to the next',
            options: [
              for (var i = 0; i < curveNames.length; i++) (i, curveNames[i]),
              (kAnimHold, 'Hold'),
            ],
            selected: sel.curve,
            onSelected: (v) {
              final ks = [for (final k in keys) k.clone()];
              ks[_sel].curve = v;
              widget.onChanged(ks);
            },
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in presets)
              ActionChip(
                label: Text(p.$1),
                onPressed: () =>
                    widget.onChanged([for (final k in p.$2) k.clone()]),
              ),
          ],
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.keys, this.sel);

  final List<AnimKey> keys;
  final int sel;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(r, Paint()..color = K.panel2);
    final grid = Paint()
      ..color = const Color(0xFF34343D)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(
        Offset(size.width * i / 4, 0),
        Offset(size.width * i / 4, size.height),
        grid,
      );
      canvas.drawLine(
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
        grid,
      );
    }
    final path = Path();
    for (var i = 0; i <= 120; i++) {
      final t = i / 120;
      final v = clampD(curveValueAt(keys, t) ?? t, 0, 1);
      final o = Offset(t * size.width, (1 - v) * size.height);
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = K.acc
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < keys.length; i++) {
      final o = Offset(
        keys[i].t * size.width,
        (1 - clampD(keys[i].v, 0, 1)) * size.height,
      );
      canvas.drawCircle(
        o,
        i == sel ? 9 : 7,
        Paint()..color = const Color(0xFFF2F2F5),
      );
      canvas.drawCircle(
        o,
        i == sel ? 9 : 7,
        Paint()
          ..color = K.acc
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter o) => true;
}

// ---- a macro: the parameters it sends to

class MacroSection extends StatelessWidget {
  const MacroSection({super.key, required this.app, required this.c});

  final AppState app;
  final Control c;

  @override
  Widget build(BuildContext context) {
    final pad = c.kind == ControlKind.pad;
    return SectionCard(
      title: 'Parameters',
      footer: 'The value of the control, in its own range, goes through each curve to the range of each parameter. From above To inverts.',
      trailing: KButton(
        icon: Icons.add_rounded,
        label: 'Add',
        size: 32,
        onTap: () async {
          final p = await pickParam(context, app);
          if (p != null) {
            final n = app.addToMacro(c.id, [p]);
            app.say(n == 0 ? 'Nothing to add there' : 'Added');
          }
        },
      ),
      children: [
        for (var i = 0; i < c.targets.length; i++) _target(context, i, pad),
        if (c.targets.length > 1 && !pad) ...[
          const SizedBox(height: 10),
          ChipRow<int>(
            label: 'The tile shows the value of',
            options: [
              (-1, 'Itself'),
              for (var i = 0; i < c.targets.length; i++)
                (i, _short(c.targets[i])),
            ],
            selected: c.feedback,
            onSelected: (v) => app.update(c.id, (x) => x.feedback = v),
          ),
        ],
      ],
    );
  }

  String _short(Target t) {
    final parts = t.path.split('/').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? t.path : parts.last;
  }

  Widget _target(BuildContext context, int i, bool pad) {
    final t = c.targets[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: K.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: K.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.label.isEmpty ? t.path : t.label,
                  style: K.mono.copyWith(fontSize: 11.5, color: K.text),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18, color: K.dim),
                onPressed: () => app.update(c.id, (x) {
                  x.targets.removeAt(i);
                  if (x.feedback == i) {
                    x.feedback = -1;
                  } else if (x.feedback > i) {
                    x.feedback--;
                  }
                }),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: NumberRow(
                  label: 'From',
                  value: t.outMin,
                  onChanged: (v) => app.update(
                    c.id,
                    (x) => x.targets[i].outMin = v,
                    coalesce: 'tmin$i',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NumberRow(
                  label: 'To',
                  value: t.outMax,
                  onChanged: (v) => app.update(
                    c.id,
                    (x) => x.targets[i].outMax = v,
                    coalesce: 'tmax$i',
                  ),
                ),
              ),
            ],
          ),
          SliderRow(
            label: 'Curve',
            value: math.log(t.curve) / math.ln10,
            min: -1,
            max: 1,
            format: (v) => math.pow(10, v).toStringAsFixed(2),
            onChanged: (v) => app.update(
              c.id,
              (x) => x.targets[i].curve = tidy(math.pow(10, v).toDouble(), 3),
              coalesce: 'tcurve$i',
            ),
          ),
          if (pad)
            ChipRow<int>(
              options: const [(0, 'X axis'), (1, 'Y axis')],
              selected: t.axis,
              onSelected: (v) => app.update(c.id, (x) => x.targets[i].axis = v),
            ),
        ],
      ),
    );
  }
}

// ---- the balls of a pad

class BallsSection extends StatefulWidget {
  const BallsSection({super.key, required this.app, required this.c});

  final AppState app;
  final Control c;

  @override
  State<BallsSection> createState() => _BallsSectionState();
}

class _BallsSectionState extends State<BallsSection> {
  int _ball = 0;

  AppState get app => widget.app;
  Control get c => widget.c;

  void _balls(void Function(Control x) f, {String key = ''}) =>
      app.update(c.id, (x) {
        _ensure(x);
        f(x);
      }, coalesce: key);

  static void _ensure(Control x) {
    while (x.balls.length < x.count) {
      x.balls.add(
        x.balls.isEmpty
              ? Ball(minX: x.min, maxX: x.max, minY: x.min, maxY: x.max)
              : x.balls.last.clone()
          ..px = ''
          ..py = ''
          ..name = '',
      );
    }
    if (x.balls.length > x.count) x.balls = x.balls.sublist(0, x.count);
    while (x.points.length < x.count) {
      x.points.add([(x.min + x.max) / 2, (x.min + x.max) / 2]);
    }
    if (x.points.length > x.count) x.points = x.points.sublist(0, x.count);
  }

  @override
  Widget build(BuildContext context) {
    final i = clampI(_ball, 0, math.max(0, c.count - 1));
    final b = i < c.balls.length ? c.balls[i] : null;
    return SectionCard(
      title: 'Balls',
      footer: 'Each finger takes the nearest free ball. A ball sends its X and Y to the addresses of one device.',
      children: [
        SliderRow(
          label: 'How many',
          value: c.count.toDouble(),
          min: 1,
          max: 16,
          divisions: 15,
          format: (v) => v.round().toString(),
          onChanged: (v) => _balls((x) => x.count = v.round(), key: 'count'),
        ),
        const SizedBox(height: 4),
        ChipRow<int>(
          options: [for (var k = 0; k < c.count; k++) (k, '${k + 1}')],
          selected: i,
          onSelected: (k) => setState(() => _ball = k),
        ),
        if (b != null) ...[
          const SizedBox(height: 10),
          TextRow(
            label: 'Name',
            value: b.name,
            onChanged: (s) => _balls((x) => x.balls[i].name = s, key: 'bn$i'),
          ),
          _address(
            context,
            'X address',
            b.px,
            (scope, path) => _balls((x) {
              x.boundScope = scope;
              x.balls[i].px = path;
              x.boundLabel = '';
            }),
          ),
          _address(
            context,
            'Y address',
            b.py,
            (scope, path) => _balls((x) {
              x.boundScope = scope;
              x.balls[i].py = path;
            }),
          ),
          Row(
            children: [
              Expanded(
                child: NumberRow(
                  label: 'X min',
                  value: b.minX,
                  onChanged: (v) =>
                      _balls((x) => x.balls[i].minX = v, key: 'bx0$i'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NumberRow(
                  label: 'X max',
                  value: b.maxX,
                  onChanged: (v) => _balls(
                    (x) => x.balls[i].maxX = v > x.balls[i].minX
                        ? v
                        : x.balls[i].minX + 1,
                    key: 'bx1$i',
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: NumberRow(
                  label: 'Y min',
                  value: b.minY,
                  onChanged: (v) =>
                      _balls((x) => x.balls[i].minY = v, key: 'by0$i'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NumberRow(
                  label: 'Y max',
                  value: b.maxY,
                  onChanged: (v) => _balls(
                    (x) => x.balls[i].maxY = v > x.balls[i].minY
                        ? v
                        : x.balls[i].minY + 1,
                    key: 'by1$i',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AccentRow(
            value: b.accent,
            onChanged: (a) => _balls(
              (x) => x.balls[i].accent = a == K.accents.first ? '' : a,
            ),
          ),
          SwitchRow(
            label: 'A physics of its own',
            value: b.own,
            onChanged: (v) => _balls((x) => x.balls[i].own = v),
          ),
          if (b.own)
            physicsFields(
              b.physics,
              (f) => _balls((x) => f(x.balls[i].physics), key: 'bp$i'),
              compact: true,
            ),
        ],
      ],
    );
  }

  Widget _address(
    BuildContext context,
    String label,
    String value,
    void Function(int scope, String path) onPick,
  ) {
    return Row(
      children: [
        Expanded(
          child: TextRow(
            label: label,
            value: value,
            mono: true,
            hint: '/device/x',
            onChanged: (s) => _balls((x) {
              final b = x.balls[_ball];
              if (label.startsWith('X')) {
                b.px = Ball.cleanAddress(s);
              } else {
                b.py = Ball.cleanAddress(s);
              }
            }, key: 'ba$label$_ball'),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.travel_explore_rounded, color: K.acc),
          tooltip: 'Pick from the explorer',
          onPressed: () async {
            final p = await pickParam(context, app);
            if (p == null) return;
            if (c.boundScope != 0 &&
                c.boundScope != p.$1 &&
                c.balls.any((b) => b.px.isNotEmpty || b.py.isNotEmpty)) {
              app.say('All the addresses of a pad are on one device');
              return;
            }
            onPick(p.$1, p.$2);
          },
        ),
      ],
    );
  }
}
