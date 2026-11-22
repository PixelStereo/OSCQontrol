// The physics of a control's numbers (Lemur's): one body per number, in the 0..1 of its range, that goes toward
// where the hand is (Interpolate) or is held to it by a spring and goes on by itself when the hand lets go
// (Mass-Spring: attracted to the finger, then thrown or pulled back: friction, tension, the bounce on the walls).
import 'dart:math' as math;

import 'control.dart';
import 'json.dart';

class Body {
  Body(int n)
      : pos = List.filled(n, 0),
        vel = List.filled(n, 0),
        target = List.filled(n, 0),
        hand = List.filled(n, false);

  final List<double> pos, vel, target; // 0..1 of each number's range (vel per second)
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

Physics physicsFor(Control c, int i) => c.kind == ControlKind.points ? c.physicsOf(i ~/ 2) : c.physics;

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

/// One step of [dt] seconds. True while something still moves (or is held by the hand and not there yet).
bool stepBody(Control c, Body b, double dt) {
  var moving = false;
  for (var i = 0; i < b.pos.length; i++) {
    final p = physicsFor(c, i);
    final t = b.target[i];
    var u = b.pos[i], v = b.vel[i];
    if (p.mode == Physics.none) {
      u = t;
      v = 0;
    } else if (p.mode == Physics.interpolate) {
      u += (t - u) * (1 - math.exp(-p.rate * dt));
      v = 0;
      if ((t - u).abs() < 5e-4) {
        u = t;
      } else {
        moving = true;
      }
    } else {
      final pull = b.holds(i) ? p.attraction : p.tension;
      v += pull * (t - u) * dt;
      v *= math.exp(-p.friction * dt);
      u += v * dt;
      if (u < 0) {
        u = 0;
        v = -v * p.wall;
      }
      if (u > 1) {
        u = 1;
        v = -v * p.wall;
      }
      if (v.abs() > 2e-3 || (pull > 0 && (t - u).abs() > 5e-4)) {
        moving = true;
      } else {
        v = 0;
      }
    }
    b.pos[i] = u;
    b.vel[i] = v;
  }
  return moving;
}
