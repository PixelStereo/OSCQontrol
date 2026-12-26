// Playing the page: what a finger does to a control becomes values sent to the devices (through the tile's filters,
// its physics and its macro), and what the devices say comes back to the tiles.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/control.dart';
import '../core/filters.dart';
import '../core/json.dart';
import '../core/mapping.dart';
import '../core/physics.dart';
import '../core/tree.dart';
import 'devices.dart';
import 'store.dart';

typedef Address = (int scope, String path);

class Engine {
  Engine(this.devices, this.store) {
    devices.onValue = _onDeviceValue;
    devices.onTree = (_) => syncBound();
  }

  final DeviceManager devices;
  final Store store;

  final Map<int, ValueNotifier<int>> _notifiers = {};
  final Map<Address, Set<int>> _index = {};
  Set<Address> _listened = {};
  final Set<Control> _shown = Set.identity();
  final Map<int, Body> _bodies = {};
  final Map<int, List<double>> _lastSent = {};
  final Set<int> _pressed = {};
  final FilterRunner filters = FilterRunner();
  final Map<Address, List<dynamic>> _pending = {};
  Timer? _flush, _loop;
  final Stopwatch _clock = Stopwatch();
  int _frame = 0;

  /// Tells a listener (the OSCQontrol device) that an own value was set from the page.
  void Function(Control c)? onControlSet;

  ValueNotifier<int> notifierOf(int id) =>
      _notifiers.putIfAbsent(id, () => ValueNotifier(0));

  void bump(int id) {
    final n = _notifiers[id];
    if (n != null) n.value++;
  }

  void bumpAll() {
    for (final n in _notifiers.values) {
      n.value++;
    }
  }

  void dispose() {
    _flush?.cancel();
    _loop?.cancel();
    for (final n in _notifiers.values) {
      n.dispose();
    }
  }

  // ---- what devices say

  void _onDeviceValue(int scope, String path) {
    final ids = _index[(scope, path)];
    if (ids == null) return;
    for (final id in ids) {
      bump(id);
    }
  }

  /// A control shown outside the pages (on a row of the explorer): heard and redrawn like a tile, until [hide].
  void show(Control c) {
    _shown.add(c);
    reindex();
  }

  void hide(Control c) {
    if (_shown.remove(c)) reindex();
  }

  /// Listens to every address the controls show; remembers which control shows which.
  void reindex() {
    _index.clear();
    for (final c in store.controls.followedBy(_shown)) {
      for (final p in c.boundPaths) {
        (_index[(c.boundScope, p)] ??= {}).add(c.id);
      }
      for (final t in c.targets) {
        (_index[(t.scope, t.path)] ??= {}).add(c.id);
      }
    }
    final now = _index.keys.toSet();
    for (final a in _listened.difference(now)) {
      devices.ignore(a.$1, a.$2);
    }
    for (final a in now) {
      devices.listen(a.$1, a.$2);
    }
    _listened = now;
  }

  /// The tiles that show a parameter take its range, unit and choices (unless the range is the tile's own).
  void syncBound() {
    var changed = false;
    for (final c in store.controls) {
      if (c.bound && c.boundParam.isNotEmpty && c.kind != ControlKind.points) {
        final info = devices.info(c.boundScope, c.boundParam);
        if (info == null) continue;
        final ro = !info.canWrite || info.signal;
        if (c.readOnly != ro) {
          c.readOnly = ro;
          changed = true;
        }
        if (c.signal != info.signal) {
          c.signal = info.signal;
          changed = true;
        }
        if (c.kind == ControlKind.slider &&
            !c.ownRange &&
            info.isNumber &&
            c.boundParam2.isEmpty) {
          if (c.min != info.min || c.max != info.max || c.step != info.step) {
            c
              ..min = info.min
              ..max = info.max
              ..step = info.step;
            changed = true;
          }
          if (c.unit != info.unit && info.unit.isNotEmpty && c.unit.isEmpty) {
            c.unit = info.unit;
            changed = true;
          }
        }
        if (c.kind == ControlKind.choice &&
            info.type == ParamType.choice &&
            !listEquals(c.choices, info.choices) &&
            info.choices.isNotEmpty) {
          c.choices = List.of(info.choices);
          changed = true;
        }
      }
    }
    if (changed) {
      store.touch();
    }
    bumpAll();
  }

  // ---- what a tile shows

  /// The numbers of a control as shown: the physics' body when it moves, else what the device says, else its own.
  List<double> numbers(Control c) {
    final b = _bodies[c.id];
    if (b != null) return fromUnits(c, b.pos);
    return raw(c);
  }

  bool isPressed(int id) => _pressed.contains(id);

  List<double> raw(Control c) {
    if (c.physTarget != 0) {
      // a view of a physics setting of another control
      final target = store.byId(c.physTarget);
      final f = target == null ? null : physicsField(target, c.physKey);
      return [f == null ? c.value : clampD(f.value, c.min, c.max)];
    }
    switch (c.kind) {
      case ControlKind.slider:
      case ControlKind.toggle:
      case ControlKind.choice:
        if (c.macro) {
          final fb = c.feedback;
          if (fb >= 0 && fb < c.targets.length) {
            final t = c.targets[fb];
            final v = devices.number(t.scope, t.path);
            if (v != null) {
              if (c.kind == ControlKind.slider) {
                return [fromUnit(c, targetUnit(t, v))];
              }
              return [targetUnit(t, v) >= 0.5 ? 1 : 0];
            }
          }
          return [c.value];
        }
        if (c.boundParam.isNotEmpty) {
          final v = devices.number(c.boundScope, c.boundParam);
          if (v != null) {
            return [
              c.kind == ControlKind.slider
                  ? clampD(v, math.min(c.min, c.max), math.max(c.min, c.max))
                  : v,
            ];
          }
        }
        return [c.value];
      case ControlKind.button:
        if (c.signal) {
          // how many came: the lamp flashes when it changes
          return [
            (devices.device(c.boundScope)?.received[c.boundParam] ?? 0)
                .toDouble(),
          ];
        }
        return [_pressed.contains(c.id) ? 1 : 0];
      case ControlKind.text:
        // not the words: enough to see that they changed
        final t = textOf(c);
        return [t.hashCode.toDouble(), t.length.toDouble()];
      case ControlKind.pad:
        if (c.boundParam.isNotEmpty && c.boundParam2.isNotEmpty) {
          return [
            _padUnit(c, c.boundParam, c.value),
            _padUnit(c, c.boundParam2, c.value2),
          ];
        }
        return [c.value, c.value2];
      case ControlKind.points:
        return [
          for (var i = 0; i < c.count; i++) ...[
            if (i < c.balls.length && c.balls[i].px.isNotEmpty)
              (devices.number(c.boundScope, c.balls[i].px) ?? _pt(c, i, 0))
            else
              _pt(c, i, 0),
            if (i < c.balls.length && c.balls[i].py.isNotEmpty)
              (devices.number(c.boundScope, c.balls[i].py) ?? _pt(c, i, 1))
            else
              _pt(c, i, 1),
          ],
        ];
      case ControlKind.multi:
        return List.of(c.multi);
      case ControlKind.adsr:
        return List.of(c.adsr);
      case ControlKind.color:
        return List.of(c.rgb);
      case ControlKind.group:
        return const [];
    }
  }

  /// The words a text control shows: the device's, else its own.
  String textOf(Control c) {
    var t = c.text;
    if (c.boundParam.isNotEmpty) {
      final n = devices.node(c.boundScope, c.boundParam);
      if (n != null) {
        final v = n.value;
        t = n.isMulti ? n.words : (v.isEmpty ? '' : '${v.first ?? ''}');
      }
    }
    return t.length > Control.textMax ? t.substring(0, Control.textMax) : t;
  }

  /// Words typed into a text control. false: not taken (a message of several values wants one word for each).
  bool setText(Control c, String text) {
    if (c.kind != ControlKind.text || _locked(c) || c.signal || c.readOnly) {
      return false;
    }
    final t = text.length > Control.textMax
        ? text.substring(0, Control.textMax)
        : text;
    if (c.boundParam.isNotEmpty) {
      final ok = devices.write(c.boundScope, c.boundParam, [t]);
      bump(c.id);
      return ok;
    }
    c.text = t;
    _own(c);
    return true;
  }

  double _pt(Control c, int i, int axis) =>
      i < c.points.length ? c.points[i][axis] : 0;

  /// A pad that is a view of two parameters: each parameter's value on 0..1 of the pad.
  double _padUnit(Control c, String param, double fallback) {
    final info = devices.info(c.boundScope, param);
    final v = devices.number(c.boundScope, param);
    if (info == null || v == null || !info.isNumber) return fallback;
    final span = info.max - info.min;
    return span == 0 ? 0 : clampD((v - info.min) / span, 0, 1);
  }

  // ---- the hand

  /// A widget past the free limit does not answer: the hand is told (the paywall opens) and nothing goes out.
  bool _locked(Control c) {
    if (store.isActive(c)) return false;
    onLocked?.call();
    return true;
  }

  /// Tells a listener that a locked widget was played.
  void Function()? onLocked;

  void begin(Control c) {
    if (_locked(c)) return;
    _pressed.add(c.id);
    if (c.kind == ControlKind.button) bump(c.id);
    final b = _bodies[c.id];
    if (b != null) b.held = true;
  }

  /// The hand moves the control to [nums] (a Points control: the ball [ball] only).
  void input(Control c, List<double> nums, {int? ball}) {
    if (c.signal || c.readOnly || !store.isActive(c)) return;
    if (c.moving) {
      final b = _bodies.putIfAbsent(c.id, () {
        final n = raw(c).length;
        final nb = Body(n);
        final u = toUnits(c, raw(c));
        for (var i = 0; i < n; i++) {
          nb.pos[i] = u[i];
          nb.target[i] = u[i];
        }
        return nb;
      });
      final u = toUnits(c, nums);
      final indices = ball != null
          ? [2 * ball, 2 * ball + 1]
          : List.generate(b.pos.length, (i) => i);
      for (final i in indices) {
        if (i < b.target.length && i < u.length) {
          b.target[i] = u[i];
          b.hand[i] = true;
        }
      }
      b.held = true;
      _startLoop();
      return;
    }
    _deliver(c, nums, ball: ball);
  }

  void end(Control c, {int? ball}) {
    _pressed.remove(c.id);
    final b = _bodies[c.id];
    if (b != null) {
      if (ball != null) {
        for (final i in [2 * ball, 2 * ball + 1]) {
          if (i < b.hand.length) b.hand[i] = false;
        }
      } else {
        b.hand.fillRange(0, b.hand.length, false);
      }
      b.held = b.hand.any((h) => h);
      _startLoop();
    }
    if (c.kind == ControlKind.button) bump(c.id);
  }

  /// A discrete control: one value, at once.
  void set(Control c, double v) {
    begin(c);
    input(c, [v]);
    end(c);
  }

  /// A button pressed or let go.
  void press(Control c, bool down) {
    if (!store.isActive(c)) {
      if (down) onLocked?.call();
      return;
    }
    if (down) {
      begin(c);
      _deliver(c, [1]);
    } else {
      _deliver(c, [0]);
      end(c);
    }
  }

  /// A value that comes from outside (OSCQontrol's own OSC device): set as if by hand.
  void external(Control c, List<double> nums) {
    // from the network: nothing to tell the hand
    if (!store.isActive(c)) return;
    begin(c);
    input(c, nums);
    end(c);
  }

  /// What a control shows goes back to its default: the DEFAULT_VALUE the device announces, written to it (there is no reset address).
  void reset(Control c) {
    if (_locked(c)) return;
    if (c.boundParam.isNotEmpty) {
      final info = devices.info(c.boundScope, c.boundParam);
      if (info != null && info.defaultValue != null) {
        final d = info.defaultValue;
        if (d is num) {
          devices.setNumber(c.boundScope, c.boundParam, d.toDouble());
        } else if (d is bool) {
          devices.setNumber(c.boundScope, c.boundParam, d ? 1 : 0);
        }
        return;
      }
    }
    switch (c.kind) {
      case ControlKind.slider:
        set(c, c.def);
      case ControlKind.pad:
        begin(c);
        input(c, [c.def, c.def]);
        end(c);
      case ControlKind.toggle:
        set(c, 0);
      default:
        break;
    }
  }

  /// The device announces a default for this parameter (the tile shows a reset button).
  bool canReset(Control c) {
    if (c.signal || c.readOnly || c.boundParam.isEmpty) return false;
    final info = devices.info(c.boundScope, c.boundParam);
    return info != null && info.defaultValue != null;
  }

  // ---- through the filters, then out

  void _deliver(Control c, List<double> nums, {int? ball}) {
    var out = nums;
    if ((c.kind == ControlKind.slider || c.kind == ControlKind.toggle) &&
        c.hasFilters &&
        nums.isNotEmpty) {
      final u = unitOf(c, nums[0]);
      final f = filters.input(c.id, c.filters, u);
      if (f == null) return;
      out = [
        c.kind == ControlKind.toggle ? (f >= 0.5 ? 1.0 : 0.0) : fromUnit(c, f),
      ];
      _startLoop();
    }
    _route(c, out, ball: ball);
  }

  void _route(Control c, List<double> nums, {int? ball}) {
    if (c.signal || c.readOnly) return;
    switch (c.kind) {
      case ControlKind.slider:
      case ControlKind.toggle:
      case ControlKind.choice:
      case ControlKind.button:
        if (nums.isEmpty) return;
        _routeSingle(c, nums[0]);
      case ControlKind.pad:
        if (nums.length < 2) return;
        _routePad(c, nums[0], nums[1]);
      case ControlKind.points:
        _routePoints(c, nums, ball);
      case ControlKind.multi:
        c.multi = [
          for (var i = 0; i < c.count; i++)
            i < nums.length
                ? clampD(
                    nums[i],
                    math.min(c.min, c.max),
                    math.max(c.min, c.max),
                  )
                : c.def,
        ];
        _own(c);
      case ControlKind.adsr:
        for (var i = 0; i < 4 && i < nums.length; i++) {
          c.adsr[i] = clampD(nums[i], 0, i == 2 ? 1 : c.max);
        }
        _own(c);
      case ControlKind.color:
        for (var i = 0; i < 3 && i < nums.length; i++) {
          c.rgb[i] = clampD(nums[i], 0, 1);
        }
        _own(c);
      case ControlKind.group:
      case ControlKind.text: // by setText
        break;
    }
  }

  void _own(Control c) {
    bump(c.id);
    store.onChanged?.call();
    onControlSet?.call(c);
  }

  void _routeSingle(Control c, double v) {
    final value = c.clamped(v);
    if (c.physTarget != 0) {
      final target = store.byId(c.physTarget);
      if (target != null) physicsField(target, c.physKey)?.set(value);
      c.value = value;
      _own(c);
      return;
    }
    if (c.macro) {
      if (c.kind == ControlKind.button &&
          value < 0.5 &&
          c.widgetName == 'tap') {
        // a tap sends its scene when pressed, nothing when let go
      } else {
        final u = c.kind == ControlKind.slider
            ? unitOf(c, value)
            : (value >= 0.5 ? 1.0 : 0.0);
        for (final t in c.targets) {
          _sendTarget(t, u);
        }
      }
      if (c.kind != ControlKind.button) c.value = value;
      _own(c);
      return;
    }
    if (c.boundParam.isNotEmpty) {
      final info = devices.info(c.boundScope, c.boundParam);
      if (c.kind == ControlKind.button) {
        if (value >= 0.5) {
          _write(
            c.boundScope,
            c.boundParam,
            info == null ? const [null] : _valuesFor(info, 1),
            now: true,
          );
        }
        return;
      }
      if (info == null) return;
      final discrete = info.type != ParamType.float;
      _write(
        c.boundScope,
        c.boundParam,
        _valuesFor(info, value),
        now: discrete,
      );
      return;
    }
    if (c.kind != ControlKind.button) c.value = value;
    _own(c);
  }

  List<dynamic> _valuesFor(ParamInfo info, double v) {
    switch (info.type) {
      case ParamType.float:
        return [v];
      case ParamType.int:
        return [v.round()];
      case ParamType.bool:
        return [v >= 0.5];
      case ParamType.choice:
        final i = v.round();
        return [i >= 0 && i < info.choices.length ? info.choices[i] : ''];
      case ParamType.trigger:
      case ParamType.text:
        return const [null];
    }
  }

  void _sendTarget(Target t, double u) {
    final info = devices.info(t.scope, t.path);
    if (info == null || !info.canWrite) return;
    switch (info.type) {
      case ParamType.float:
        _write(t.scope, t.path, [targetValue(t, u)]);
      case ParamType.int:
        _write(t.scope, t.path, [targetValue(t, u, integer: true)], now: true);
      case ParamType.bool:
        _write(t.scope, t.path, [targetValue(t, u) >= 0.5], now: true);
      case ParamType.choice:
        final i = targetValue(t, u, integer: true).round();
        if (i >= 0 && i < info.choices.length) {
          _write(t.scope, t.path, [info.choices[i]], now: true);
        }
      case ParamType.trigger:
        if (u >= 0.5) _write(t.scope, t.path, const [null], now: true);
      case ParamType.text:
        break;
    }
  }

  void _routePad(Control c, double x, double y) {
    final cx = clampD(x, c.min, c.max), cy = clampD(y, c.min, c.max);
    if (c.macro) {
      final ux = unitOf(c, cx), uy = unitOf(c, cy);
      for (final t in c.targets) {
        _sendTarget(t, t.axis == 1 ? uy : ux);
      }
      c
        ..value = cx
        ..value2 = cy;
      _own(c);
      return;
    }
    if (c.boundParam.isNotEmpty) {
      final ux = unitOf(c, cx), uy = unitOf(c, cy);
      _padWrite(c.boundScope, c.boundParam, ux);
      if (c.boundParam2.isNotEmpty) _padWrite(c.boundScope, c.boundParam2, uy);
      return;
    }
    c
      ..value = cx
      ..value2 = cy;
    _own(c);
  }

  void _padWrite(int scope, String path, double u) {
    final info = devices.info(scope, path);
    if (info == null || !info.canWrite || !info.isNumber) return;
    final v = info.min + clampD(u, 0, 1) * (info.max - info.min);
    _write(scope, path, [info.type == ParamType.int ? v.round() : v]);
  }

  void _routePoints(Control c, List<double> nums, int? ball) {
    for (var i = 0; i < c.count; i++) {
      if (ball != null && i != ball) continue;
      if (2 * i + 1 >= nums.length) break;
      final r = c.pointRange(i);
      final x = clampD(nums[2 * i], r[0], r[1]),
          y = clampD(nums[2 * i + 1], r[2], r[3]);
      if (i < c.points.length) c.points[i] = [x, y];
      if (i < c.balls.length) {
        final b = c.balls[i];
        if (b.px.isNotEmpty) _write(c.boundScope, b.px, [x]);
        if (b.py.isNotEmpty) _write(c.boundScope, b.py, [y]);
      }
    }
    _own(c);
  }

  // ---- out to the devices, at most once per frame for a number

  void _write(
    int scope,
    String path,
    List<dynamic> values, {
    bool now = false,
  }) {
    if (now) {
      _flushNow();
      devices.write(scope, path, values);
      return;
    }
    _pending[(scope, path)] = values;
    _flush ??= Timer(const Duration(milliseconds: 8), () {
      _flush = null;
      _flushNow();
    });
  }

  void _flushNow() {
    _flush?.cancel();
    _flush = null;
    if (_pending.isEmpty) return;
    final batch = Map<Address, List<dynamic>>.of(_pending);
    _pending.clear();
    // A pad can update both components before feedback for either one arrives.
    // Send the pair together, keeping devices and unrelated addresses separate.
    final parts = <Address, Map<int, dynamic>>{};
    batch.forEach((a, v) {
      final arg = RemoteNode.argOf(a.$2);
      if (arg > 0 && v.length == 1) {
        final key = (a.$1, RemoteNode.basePath(a.$2));
        (parts[key] ??= {})[arg] = v.first;
      } else {
        devices.write(a.$1, a.$2, v);
      }
    });
    parts.forEach((a, changes) => devices.writeParts(a.$1, a.$2, changes));
  }

  // ---- time: physics and filters

  void _startLoop() {
    if (_loop != null) return;
    _clock
      ..reset()
      ..start();
    _frame = 0;
    var last = Duration.zero;
    _loop = Timer.periodic(const Duration(milliseconds: 16), (t) {
      final now = _clock.elapsed;
      final dt = (now - last).inMicroseconds / 1e6;
      last = now;
      _frame++;
      _stepAll(dt);
      if (_bodies.isEmpty && !filters.active) {
        t.cancel();
        _loop = null;
      }
    });
  }

  void _stepAll(double dt) {
    for (final id in List.of(_bodies.keys)) {
      final c = store.byId(id);
      final b = _bodies[id];
      if (c == null || b == null) {
        _bodies.remove(id);
        continue;
      }
      final moving = stepBody(c, b, dt);
      final nums = fromUnits(c, b.pos);
      final last = _lastSent[id];
      if (last == null || last.length != nums.length || _differs(last, nums)) {
        _lastSent[id] = nums;
        _deliver(c, nums);
      }
      bump(id);
      if (!moving && !b.held) {
        _bodies.remove(id);
        _lastSent.remove(id);
        bump(id);
      }
    }
    for (final (id, u) in filters.step(dt)) {
      final c = store.byId(id);
      if (c == null) continue;
      _route(c, [
        c.kind == ControlKind.toggle ? (u >= 0.5 ? 1.0 : 0.0) : fromUnit(c, u),
      ]);
      bump(id);
    }
  }

  static bool _differs(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-6) return true;
    }
    return false;
  }

  int get frame => _frame;
}
