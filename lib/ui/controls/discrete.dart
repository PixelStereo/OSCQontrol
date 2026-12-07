// The widgets of a switch, a choice, a button and a color.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/mapping.dart';
import '../dialogs.dart';
import '../theme.dart';
import '../touch.dart';
import 'painting.dart';
import 'sliders.dart';

class SwitchTile extends StatelessWidget {
  const SwitchTile({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  Widget build(BuildContext context) {
    final on = args.v >= 0.5;
    final a = args.accent;
    return TouchSurface(
      enabled: !args.locked,
      onDown: (id, p, s) {
        args.engine.begin(args.c);
        args.engine.input(args.c, [on ? 0 : 1]);
        args.engine.end(args.c);
        if (args.haptics) K.bump();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        decoration: BoxDecoration(
          color: on ? a.withValues(alpha: 0.14) : K.panel2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? a : K.line, width: on ? 1.4 : 1),
          boxShadow: on
              ? [BoxShadow(color: a.withValues(alpha: 0.25), blurRadius: 12)]
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: LayoutBuilder(
          builder: (context, box) {
            final d = math.max(6.0, math.min(14.0, box.maxHeight - 4));
            return ClipRect(
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    width: d,
                    height: d,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? a : K.panel3,
                      boxShadow: on ? K.glow(a, blur: 10) : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      on ? 'On' : 'Off',
                      style: K.label(
                        size: box.maxHeight < 26 ? 12 : 15,
                        color: on ? a : K.dim,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class ChoiceButtons extends StatelessWidget {
  const ChoiceButtons({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  Widget build(BuildContext context) {
    final c = args.c;
    final sel = args.v.round();
    return LayoutBuilder(
      builder: (context, box) {
        final n = c.choices.length;
        // all on one row when each gets 46 points or more, else as many as fit with 74 points each
        final single = n > 0 && box.maxWidth / n >= 46;
        final perRow = single
            ? n
            : math.max(1, math.min(n, (box.maxWidth / 74).floor()));
        final rows = (n / perRow).ceil();
        final gap = 6.0;
        final rowH = math.min(
          54.0,
          math.max(34.0, (box.maxHeight - gap * (rows - 1)) / rows),
        );
        return SingleChildScrollView(
          physics: rows * (rowH + gap) > box.maxHeight
              ? const ClampingScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = 0; i < n; i++)
                SizedBox(
                  width: (box.maxWidth - gap * (perRow - 1)) / perRow,
                  height: rowH,
                  child: TouchSurface(
                    enabled: !args.locked,
                    onDown: (id, p, s) {
                      args.engine.begin(c);
                      args.engine.input(c, [i.toDouble()]);
                      args.engine.end(c);
                      if (args.haptics) K.tick();
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 100),
                      decoration: BoxDecoration(
                        color: i == sel
                            ? args.accent.withValues(alpha: 0.16)
                            : K.panel2,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: i == sel ? args.accent : K.line,
                          width: i == sel ? 1.4 : 1,
                        ),
                        boxShadow: i == sel
                            ? [
                                BoxShadow(
                                  color: args.accent.withValues(alpha: 0.25),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          c.choices[i],
                          style: K.label(
                            size: 14,
                            color: i == sel ? args.accent : K.text,
                            weight: FontWeight.w500,
                          ),
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class ChoiceMenu extends StatelessWidget {
  const ChoiceMenu({super.key, required this.args});

  final ControlBodyArgs args;

  Future<void> _pick(BuildContext context) async {
    final c = args.c;
    final i = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(c.name, style: K.label(size: 17)),
              ),
              for (var k = 0; k < c.choices.length; k++)
                ListTile(
                  title: Text(c.choices[k]),
                  trailing: k == args.v.round()
                      ? Icon(Icons.check, color: args.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, k),
                ),
            ],
          ),
        ),
      ),
    );
    if (i != null) {
      args.engine.begin(c);
      args.engine.input(c, [i.toDouble()]);
      args.engine.end(c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = args.c;
    final i = args.v.round();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: args.locked ? null : () => _pick(context),
      child: Container(
        decoration: BoxDecoration(
          color: K.panel2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: K.line),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                i >= 0 && i < c.choices.length ? c.choices[i] : '',
                style: K.label(size: 16, color: args.accent),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.unfold_more_rounded, color: K.dim, size: 20),
          ],
        ),
      ),
    );
  }
}

/// A button: hold keeps it down while the finger is on it; tap gives a short press.
class PushButton extends StatefulWidget {
  const PushButton({super.key, required this.args, required this.tap});

  final ControlBodyArgs args;
  final bool tap;

  @override
  State<PushButton> createState() => _PushButtonState();
}

class _PushButtonState extends State<PushButton> {
  int? _pointer;
  Timer? _release;

  ControlBodyArgs get a => widget.args;

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  void _up() {
    if (widget.tap) {
      _release?.cancel();
      _release = Timer(
        const Duration(milliseconds: 90),
        () => a.engine.press(a.c, false),
      );
    } else {
      a.engine.press(a.c, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _pointer != null || a.v >= 0.5;
    return TouchSurface(
      enabled: !a.locked,
      onDown: (id, p, s) {
        if (_pointer != null) return;
        _pointer = id;
        _release?.cancel();
        a.engine.press(a.c, true);
        if (a.haptics) K.bump();
        setState(() {});
      },
      onUp: (id, p, s) {
        if (id != _pointer) return;
        _pointer = null;
        _up();
        setState(() {});
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        decoration: BoxDecoration(
          color: on ? a.accent : K.panel2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? a.accent : K.line),
          boxShadow: on ? K.glow(a.accent, blur: 18, alpha: 0.6) : null,
        ),
        alignment: Alignment.center,
        child: Icon(
          widget.tap
              ? Icons.touch_app_rounded
              : Icons.radio_button_checked_rounded,
          color: on ? K.onAcc : K.dim,
          size: 26,
        ),
      ),
    );
  }
}

// ---- color

class ColorTile extends StatelessWidget {
  const ColorTile({super.key, required this.args});

  final ControlBodyArgs args;

  @override
  Widget build(BuildContext context) {
    final rgb = args.c.rgb;
    final color = Color.from(
      alpha: 1,
      red: rgb[0],
      green: rgb[1],
      blue: rgb[2],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: args.locked
          ? null
          : () async {
              final picked = await showColorSheet(context, color, args.c.name);
              if (picked != null) {
                args.engine.begin(args.c);
                args.engine.input(args.c, [picked.r, picked.g, picked.b]);
                args.engine.end(args.c);
              }
            },
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: K.line),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 14),
          ],
        ),
      ),
    );
  }
}

Future<Color?> showColorSheet(BuildContext context, Color start, String title) {
  return showModalBottomSheet<Color>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _ColorSheet(start: start, title: title),
  );
}

class _ColorSheet extends StatefulWidget {
  const _ColorSheet({required this.start, required this.title});

  final Color start;
  final String title;

  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  late HSVColor _hsv = HSVColor.fromColor(widget.start);

  Color get _color => _hsv.toColor();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.title, style: K.label(size: 17))),
                Text(
                  K.toHex(_color).toUpperCase(),
                  style: K.value(size: 14, color: K.dim),
                ),
                const SizedBox(width: 12),
                KButton(
                  label: 'Done',
                  on: true,
                  size: 36,
                  onTap: () => Navigator.pop(context, _color),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 190,
              child: TouchSurface(
                onDown: (id, p, s) => _sv(p, s),
                onMove: (id, p, s) => _sv(p, s),
                child: CustomPaint(
                  painter: _SvPainter(_hsv),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 34,
              child: TouchSurface(
                onDown: (id, p, s) => _hue(p, s),
                onMove: (id, p, s) => _hue(p, s),
                child: CustomPaint(
                  painter: _HuePainter(_hsv),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _sv(Offset p, Size s) {
    setState(
      () => _hsv = _hsv
          .withSaturation(clamp01(p.dx / s.width))
          .withValue(clamp01(1 - p.dy / s.height)),
    );
  }

  void _hue(Offset p, Size s) {
    setState(() => _hsv = _hsv.withHue(clamp01(p.dx / s.width) * 359.9));
  }
}

class _SvPainter extends CustomPainter {
  _SvPainter(this.hsv);

  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.save();
    canvas.clipRRect(r);
    final hue = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(colors: [const Color(0xFFFFFFFF), hue])
            .createShader(Offset.zero & size),
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xFF000000)],
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
    drawCap(
      canvas,
      Offset(hsv.saturation * size.width, (1 - hsv.value) * size.height),
      hsv.toColor(),
      radius: 11,
    );
  }

  @override
  bool shouldRepaint(_SvPainter o) => o.hsv != hsv;
}

class _HuePainter extends CustomPainter {
  _HuePainter(this.hsv);

  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, size.height / 2 - 9, size.width, 18),
      const Radius.circular(9),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var i = 0; i <= 6; i++)
              HSVColor.fromAHSV(1, i * 60.0 % 360, 1, 1).toColor(),
          ],
        ).createShader(r.outerRect),
    );
    drawCap(
      canvas,
      Offset(hsv.hue / 360 * size.width, size.height / 2),
      HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
      radius: 14,
    );
  }

  @override
  bool shouldRepaint(_HuePainter o) => o.hsv != hsv;
}

/// Words: shown, and for a field typed on a tap.
class TextTile extends StatelessWidget {
  const TextTile({super.key, required this.args});

  final ControlBodyArgs args;

  Future<void> _type(BuildContext context) async {
    final c = args.c;
    final typed = await promptText(
      context,
      c.name,
      initial: args.engine.textOf(c),
    );
    if (typed != null) args.engine.setText(c, typed);
  }

  @override
  Widget build(BuildContext context) {
    final c = args.c;
    final field = c.widgetName == 'field' && !args.locked;
    final words = Container(
      alignment: field ? Alignment.centerLeft : Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: field
          ? BoxDecoration(
              color: K.panel2,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: K.line),
            )
          : null,
      child: Text(
        args.engine.textOf(c),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: K.value(size: 15, color: field ? K.text : args.accent),
      ),
    );
    return field
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _type(context),
            child: words,
          )
        : words;
  }
}

/// A number with its unit, for the inspector's readouts.
String shortValue(double v) => shortNumber(v);
