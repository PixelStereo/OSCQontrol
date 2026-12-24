// The controls a hand plays: faders, knob, stepper, pads, row of sliders and envelope. They are pxs-core's shared widgets
// (gestures, steps, drawing, the same as in the desktop applications); this file only ties one to a control of the page.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pxs_flutter/pxs_flutter.dart';

import '../../core/control.dart';
import '../../core/json.dart';
import '../../core/mapping.dart';
import '../theme.dart';
import '../touch.dart';
import 'sliders.dart';

class PlayedControl extends StatefulWidget {
  /// A control that becomes another widget gets another state.
  PlayedControl({required this.args})
    : super(key: ValueKey((args.c.id, args.c.kind, args.c.widgetName)));

  final ControlBodyArgs args;

  @override
  State<PlayedControl> createState() => _PlayedControlState();
}

class _PlayedControlState extends State<PlayedControl> {
  late final PxsUiController _ui = PxsUiController(onEvent: _event);
  late final int _id;
  late final PxsUiKind _kind;
  Object? _configured;
  bool _held = false;
  bool _fresh = false; // in the very event that began the gesture
  List<double> _shown = const []; // what the widget was last given
  List<double> _target = const []; // where the hand wants the bars of a row
  final _double = DoubleTap();

  ControlBodyArgs get a => widget.args;
  Control get c => a.c;

  static PxsUiKind _kindOf(Control c) => switch (c.kind) {
    ControlKind.pad => PxsUiKind.xyPad,
    ControlKind.points => PxsUiKind.pointsPad,
    ControlKind.multi => PxsUiKind.multiSlider,
    ControlKind.adsr => PxsUiKind.adsr,
    _ => switch (c.widgetName) {
      'knob' => PxsUiKind.knob,
      'number' => PxsUiKind.stepper,
      _ => PxsUiKind.fader,
    },
  };

  @override
  void initState() {
    super.initState();
    _kind = _kindOf(c);
    _id = _ui.add(_kind);
    _sync();
  }

  @override
  void didUpdateWidget(PlayedControl old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    if (_held) a.engine.end(c); // its tile went under the finger
    _ui.dispose();
    super.dispose();
  }

  double get _span => c.max > c.min ? c.max : c.min + 1;

  /// What a double tap goes back to: the device's own default when it announces one.
  double get _default {
    final d = c.boundParam.isEmpty
        ? null
        : a.engine.devices.info(c.boundScope, c.boundParam)?.defaultValue;
    return d is num ? d.toDouble() : c.def;
  }

  void _configure() {
    final w = c.widgetName;
    final step = c.step <= 0 ? 0.01 : c.step;
    final decimals = stepDecimals(c.step);
    final balls = _kind == PxsUiKind.pointsPad
        ? [
            for (var i = 0; i < c.count; i++)
              (
                c.pointRange(i).join(' '),
                i < c.balls.length ? c.balls[i].accent : '',
              ),
          ].join(',')
        : '';
    final wanted = (
      (c.min, c.max, step, c.curve, c.unit, _default, c.count),
      (a.accent, a.narrow, a.locked, c.moving, balls),
    );
    if (wanted == _configured) return;
    _configured = wanted;
    final ui = _ui.ui;
    ui.setAccent(_id, a.accent.toARGB32());
    ui.setFlags(_id, readOnly: a.locked);
    void range(int n, {double? min, double? max, bool exact = false}) =>
        ui.setRange(
          _id,
          min ?? c.min,
          max ?? _span,
          number: n,
          defaultValue: _default,
          step: exact ? 0 : step,
          skew: exact || c.curve <= 0 ? 1 : c.curve,
          decimals: exact ? 4 : decimals,
          suffix: c.unit,
        );
    switch (_kind) {
      case PxsUiKind.xyPad:
        range(0, exact: true);
        range(1, exact: true);
      case PxsUiKind.pointsPad:
        ui.setValues(_id, _fitted(a.nums)); // as many balls first
        ui.setOption(_id, PxsUiOption.follow, c.moving ? 1 : 0);
        for (var i = 0; i < c.count; i++) {
          final r = c.pointRange(i);
          range(2 * i, min: r[0], max: math.max(r[1], r[0] + 1e-9));
          range(2 * i + 1, min: r[2], max: math.max(r[3], r[2] + 1e-9));
          final own = i < c.balls.length ? c.balls[i].accent : '';
          ui.setBallColor(_id, i, own.isEmpty ? 0 : K.hex(own).toARGB32());
        }
      case PxsUiKind.multiSlider:
        ui.setOption(_id, PxsUiOption.horizontal, w == 'hmulti' ? 1 : 0);
        range(0);
      case PxsUiKind.adsr:
        ui.setOption(_id, PxsUiOption.seconds, c.max <= 0 ? 2 : c.max);
      case PxsUiKind.knob:
        ui.setOption(_id, PxsUiOption.valueInside, 1);
        ui.setOption(_id, PxsUiOption.travel, 170);
        range(0);
      case PxsUiKind.fader:
        ui.setOption(
          _id,
          PxsUiOption.vertical,
          w == 'vslim' || w == 'vfader' ? 1 : 0,
        );
        ui.setOption(
          _id,
          PxsUiOption.slim,
          w == 'slim' || w == 'vslim' ? 1 : 0,
        );
        ui.setOption(_id, PxsUiOption.showValue, a.narrow ? 1 : 0);
        range(0);
      default:
        range(0);
    }
  }

  /// As many numbers as the widget has.
  List<double> _fitted(List<double> nums) {
    double at(int i, double missing) => i < nums.length ? nums[i] : missing;
    return switch (_kind) {
      PxsUiKind.xyPad => [at(0, c.value), at(1, c.value2)],
      PxsUiKind.pointsPad => [
        for (var i = 0; i < 2 * c.count; i++)
          at(i, () {
            final r = c.pointRange(i ~/ 2);
            return i.isEven ? (r[0] + r[1]) / 2 : (r[2] + r[3]) / 2;
          }()),
      ],
      PxsUiKind.multiSlider => [for (var i = 0; i < c.count; i++) at(i, c.min)],
      PxsUiKind.adsr => [for (var i = 0; i < 4; i++) at(i, 0)],
      _ => [at(0, c.value)],
    };
  }

  void _sync() {
    _configure();
    // what the device echoes does not pull the control from the hand; a physics does move it
    if (_held && !c.moving && _kind != PxsUiKind.pointsPad) return;
    _show(a.nums);
  }

  void _show(List<double> nums) {
    _ui.setValues(_id, _shown = _fitted(nums));
  }

  void _event(PxsUiEvent e) {
    if (!mounted) return;
    switch (e.kind) {
      case PxsUiEventKind.haptic:
        if (a.haptics) e.value == 0 ? K.tick() : K.bump();
      case PxsUiEventKind.ballUp:
        a.engine.end(c, ball: e.index);
      case PxsUiEventKind.edit:
        switch (PxsUiEdit.values[e.value]) {
          case PxsUiEdit.begin:
            _held = _fresh = true;
            scheduleMicrotask(() => _fresh = false);
            _target = _shown;
            a.engine.begin(c);
          case PxsUiEdit.update:
            _input(e.index);
          case PxsUiEdit.end:
            _held = false;
            a.engine.end(c);
            // a double tap, whole in one event: the device is told its default as it is, not through the filters
            if (_fresh && _isDefault) a.engine.reset(c);
          case PxsUiEdit.cancel:
            _held = false;
            _input(e.index);
            a.engine.end(c);
        }
      default:
        break;
    }
  }

  bool get _isDefault => switch (_kind) {
    PxsUiKind.fader ||
    PxsUiKind.knob ||
    PxsUiKind.stepper => _ui.values(_id).first == _default,
    PxsUiKind.xyPad => _ui.values(_id).every((v) => v == _default),
    _ => false,
  };

  void _input(int index) {
    final v = _ui.values(_id);
    switch (_kind) {
      case PxsUiKind.pointsPad:
        a.engine.input(c, [for (final x in v) tidy(x, 4)], ball: index);
      case PxsUiKind.multiSlider:
        // only the bars the hand passed: the others may be on their way to where they were sent
        _target = [
          for (var i = 0; i < v.length; i++)
            i < _shown.length && i < _target.length && v[i] == _shown[i]
                ? _target[i]
                : tidy(v[i]),
        ];
        _shown = v;
        a.engine.input(c, List.of(_target));
      case PxsUiKind.adsr:
        a.engine.input(c, [for (final x in v) tidy(x, 3)]);
      case PxsUiKind.xyPad:
        a.engine.input(c, [for (final x in v) tidy(x, 4)]);
      default:
        a.engine.input(c, [tidy(v.first)]);
    }
    if (c.moving) _show(a.engine.numbers(c));
  }

  /// A tap on the number: a stepper asks for it, on a knob two of them are a double tap like anywhere on it.
  void _type(int _) {
    if (_kind == PxsUiKind.stepper) {
      unawaited(_ask());
      return;
    }
    _double.down(Offset.zero);
    if (_double.up(Offset.zero)) {
      a.engine.reset(c);
      if (a.haptics) K.bump();
    }
  }

  Future<void> _ask() async {
    final ctrl = TextEditingController(text: shortNumber(a.v));
    double? typed() => double.tryParse(ctrl.text.replaceAll(',', '.'));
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
          onSubmitted: (_) => Navigator.pop(ctx, typed()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, typed()),
            child: const Text('Set'),
          ),
        ],
      ),
    );
    if (v != null && mounted) a.engine.set(c, clampD(v, c.min, _span));
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: a.locked, // the page scrolls under what only shows
    child: PxsUiView(
      controller: _ui,
      wheel: false,
      onType: _type,
      onLayout: (size) => _ui.setBounds(_id, Offset.zero & size),
    ),
  );
}
