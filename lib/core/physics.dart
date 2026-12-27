// The physics of a control's numbers, run by pxs-core (pxs/core/physics/physics.h): one body per number, in the 0..1 of its range, that goes toward
// where the hand is (Interpolate) or is held to it by a spring and goes on by itself when the hand lets go
// (Mass-Spring: attracted to the finger, then thrown or pulled back: friction, tension, the bounce on the walls).
import 'package:pxs_flutter/pxs_flutter.dart' show PxsPhysics;

import 'control.dart';
import 'json.dart';

class Body {
  Body(int n)
    : pos = List.filled(n, 0),
      vel = List.filled(n, 0),
      target = List.filled(n, 0),
      hand = List.filled(n, false);

  final List<double> pos,
      vel,
      target; // 0..1 of each number's range (vel per second)
  final List<bool> hand; // which numbers the hand holds
  bool held = false;

  bool holds(int i) => held && i < hand.length && hand[i];
}

/// The range of number [i] of a control.
(double, double) rangeOf(Control c, int i) {
  if (c.kind == ControlKind.points) {
    final r = c.pointRange(i ~/ 2);
    return i.isEven ? (r[0], r[1]) : (r[2], r[3]);
  }
  return (c.min, c.max);
}

Physics physicsFor(Control c, int i) =>
    c.kind == ControlKind.points ? c.physicsOf(i ~/ 2) : c.physics;

List<double> toUnits(Control c, List<double> numbers) => [
  for (var i = 0; i < numbers.length; i++)
    () {
      final (lo, hi) = rangeOf(c, i);
      return hi > lo ? clampD((numbers[i] - lo) / (hi - lo), 0, 1) : 0.0;
    }(),
];

List<double> fromUnits(Control c, List<double> units) => [
  for (var i = 0; i < units.length; i++)
    () {
      final (lo, hi) = rangeOf(c, i);
      return lo + clampD(units[i], 0, 1) * (hi - lo);
    }(),
];

/// One step of [dt] seconds, by pxs-core (each number by its own physics). True while something still moves (or is held by the hand and
/// not there yet).
bool stepBody(Control c, Body b, double dt) {
  // let go of, a number whose physics says so goes back to the control's default
  bool goesHome(int i) => physicsFor(c, i).home && !b.holds(i);
  for (var i = 0; i < b.pos.length; i++) {
    if (!goesHome(i)) continue;
    final (lo, hi) = rangeOf(c, i);
    b.target[i] = hi > lo ? clampD((c.def - lo) / (hi - lo), 0, 1) : 0;
  }
  return PxsPhysics.step(
    b.pos,
    b.vel,
    b.target,
    [
      for (var i = 0; i < b.pos.length; i++)
        () {
          final p = physicsFor(c, i);
          final settings = PxsPhysics(
            mode: p.mode,
            friction: p.friction,
            attraction: p.attraction,
            tension: p.tension,
            wall: p.wall,
            rate: p.rate,
          );
          return goesHome(i) ? settings.homing() : settings;
        }(),
    ],
    dt,
    held: b.held,
    hand: b.hand,
  );
}

/// One physics setting of a control: what a physics slider shows and sets.
class PhysicsField {
  PhysicsField(this.label, this.min, this.max, this.value, this.set);
  final String label;
  final double min, max, value;
  final void Function(double v) set;
}

/// The setting [key] of [c] ("friction"; "2.friction": its second ball's own); null when there is none.
PhysicsField? physicsField(Control c, String key) {
  if (!c.physical) return null;
  var p = c.physics;
  var name = key, who = '';
  final dot = key.indexOf('.');
  if (dot > 0) {
    final ball = (int.tryParse(key.substring(0, dot)) ?? 0) - 1;
    if (c.kind != ControlKind.points || ball < 0 || ball >= c.balls.length) {
      return null;
    }
    p = c.balls[ball].physics;
    name = key.substring(dot + 1);
    who = ' ball ${ball + 1}';
  }
  PhysicsField f(
    String label,
    double lo,
    double hi,
    double value,
    void Function(double) set,
  ) => PhysicsField('$label$who', lo, hi, value, (v) => set(clampD(v, lo, hi)));
  return switch (name) {
    'friction' => f(
      'friction',
      0,
      PxsPhysics.frictionMax,
      p.friction,
      (v) => p.friction = v,
    ),
    'attraction' => f(
      'attraction',
      0,
      PxsPhysics.attractionMax,
      p.attraction,
      (v) => p.attraction = v,
    ),
    'tension' => f(
      'tension',
      0,
      PxsPhysics.tensionMax,
      p.tension,
      (v) => p.tension = v,
    ),
    'wall' => f(
      'wall bounce',
      0,
      PxsPhysics.wallMax,
      p.wall,
      (v) => p.wall = v,
    ),
    'rate' => f(
      'speed',
      PxsPhysics.rateMin,
      PxsPhysics.rateMax,
      p.rate,
      (v) => p.rate = v,
    ),
    _ => null,
  };
}

/// A slider that is a view of one physics setting of [target] ("friction", or "2.friction" for its second ball);
/// null when there is no such setting.
Control? physicsControl(Control target, String key) {
  final f = physicsField(target, key);
  if (f == null) return null;
  return Control(name: f.label[0].toUpperCase() + f.label.substring(1))
    ..group = target.group
    ..min = f.min
    ..max = f.max
    ..step = f.max > 50 ? 1 : 0.01
    ..def = f.value
    ..value = f.value
    ..physTarget = target.id
    ..physKey = key
    ..boundLabel = 'Physics: ${target.name}';
}
