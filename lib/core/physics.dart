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
bool stepBody(Control c, Body b, double dt) => PxsPhysics.step(
  b.pos,
  b.vel,
  b.target,
  [
    for (var i = 0; i < b.pos.length; i++)
      () {
        final p = physicsFor(c, i);
        return PxsPhysics(
          mode: p.mode,
          friction: p.friction,
          attraction: p.attraction,
          tension: p.tension,
          wall: p.wall,
          rate: p.rate,
        );
      }(),
  ],
  dt,
  held: b.held,
  hand: b.hand,
);
