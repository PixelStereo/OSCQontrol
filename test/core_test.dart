import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/core/filters.dart';
import 'package:oscqontrol/core/json.dart';
import 'package:oscqontrol/core/layout.dart';
import 'package:oscqontrol/core/mapping.dart';
import 'package:oscqontrol/core/physics.dart';
import 'package:oscqontrol/core/tree.dart';

void main() {
  test(
    'widget headers use the common OSC parent and preserve display settings',
    () {
      final control = Control.fromJson({
        'name': 'Position',
        'bind': {'scope': '1', 'param': '/ankle/left/x'},
      });
      expect(control.hierarchy, 'ankle/left');
      expect(control.showName, isTrue);
      expect(control.showHierarchy, isTrue);

      control
        ..boundParam2 = '/ankle/right/y'
        ..showName = false
        ..showHierarchy = false;
      expect(control.hierarchy, 'ankle');
      for (final copy in [
        control.clone(),
        Control.fromJson(control.toJson()),
      ]) {
        expect(copy.showName, isFalse);
        expect(copy.showHierarchy, isFalse);
      }
      control.boundParam2 = '/head/y';
      expect(control.hierarchy, isEmpty);
    },
  );

  group('OSCQuery tree', () {
    final doc = {
      'FULL_PATH': '/',
      'CONTENTS': {
        'layer': {
          'FULL_PATH': '/layer',
          'CONTENTS': {
            'opacity': {
              'FULL_PATH': '/layer/opacity',
              'TYPE': 'f',
              'ACCESS': 3,
              'RANGE': [
                {'MIN': 0, 'MAX': 2},
              ],
              'VALUE': [0.5],
            },
            'mode': {
              'FULL_PATH': '/layer/mode',
              'TYPE': 's',
              'ACCESS': 3,
              'RANGE': [
                {
                  'VALS': ['a', 'b'],
                },
              ],
              'VALUE': ['b'],
            },
            'go': {'FULL_PATH': '/layer/go', 'TYPE': 'N', 'ACCESS': 2},
            'peak': {'FULL_PATH': '/layer/peak', 'TYPE': 'f', 'ACCESS': 1},
            'xy': {
              'FULL_PATH': '/layer/xy',
              'TYPE': 'ff',
              'ACCESS': 3,
              'VALUE': [0, 0],
            },
          },
        },
      },
    };

    test('parameters, actions and signals are told apart', () {
      final t = RemoteTree()..load(doc);
      final op = t.find('/layer/opacity')!.toParamInfo()!;
      expect(op.type, ParamType.float);
      expect(op.max, 2);
      expect(op.canWrite, isTrue);
      expect(t.find('/layer/mode')!.toParamInfo()!.choices, ['a', 'b']);
      expect(t.find('/layer/go')!.toParamInfo()!.type, ParamType.trigger);
      final peak = t.find('/layer/peak')!;
      expect(peak.kind, 'signal');
      expect(peak.toParamInfo()!.signal, isTrue);
      // a message of several values: words as a whole, and each value under it
      final xy = t.find('/layer/xy')!;
      expect(xy.toParamInfo()!.type, ParamType.text);
      expect(xy.words, '0 0');
      expect(t.find('/layer/xy#2')!.toParamInfo()!.type, ParamType.float);
      expect(t.leaves(), hasLength(5));
    });

    test('a value that holds a node is still a parameter', () {
      final t = RemoteTree()
        ..load({
          'FULL_PATH': '/',
          'CONTENTS': {
            'tint': {
              'FULL_PATH': '/tint',
              'TYPE': 'f',
              'ACCESS': 3,
              'VALUE': [0.0],
              'DEFAULT_VALUE': [0.0],
              'CONTENTS': {
                'enable': {
                  'FULL_PATH': '/tint/enable',
                  'TYPE': 'T',
                  'ACCESS': 3,
                },
              },
            },
          },
        });
      final n = t.find('/tint')!;
      expect(n.isParam, isTrue);
      expect(n.isContainer, isTrue);
      expect(n.toParamInfo()!.type, ParamType.float);
      expect(n.toParamInfo()!.defaultValue, 0.0);
      expect(t.leaves().map((x) => x.path), ['/tint', '/tint/enable']);
    });

    test('the signature does not change with a value', () {
      final t = RemoteTree()..load(doc);
      final s = t.signature;
      t.setValue('/layer/opacity', [1.0]);
      expect(t.signature, s);
    });
  });

  group('Control', () {
    test('a OSCQontrol file keeps what it holds', () {
      final text = File('test/fixtures/madmapper.oscqontrol')
          .readAsStringSync();
      final o = mapOf(jsonDecode(text));
      final list = listOf(o['controls']);
      expect(list, isNotEmpty);
      for (final v in list) {
        final c = Control.fromJson(mapOf(v));
        final again = Control.fromJson(c.toJson());
        expect(again.toJson(), c.toJson());
        expect(c.bound, isTrue);
        expect(c.boundParam, startsWith('/modules'));
      }
      final choice = Control.fromJson(mapOf(list[0]));
      expect(choice.kind, ControlKind.choice);
      expect(choice.choices, ['BPM', 'Relative']);
      expect(choice.value, 1);
    });

    test('a macro keeps its targets and its feedback', () {
      final c = Control(name: 'Macro')
        ..id = 4
        ..targets = [
          Target(scope: 1, path: '/a', outMin: 2, outMax: 9, curve: 2),
          Target(scope: 2, path: '/b'),
        ]
        ..feedback = 1;
      final r = Control.fromJson(c.toJson());
      expect(r.targets, hasLength(2));
      expect(r.targets[0].outMax, 9);
      expect(r.targets[0].curve, 2);
      expect(r.feedback, 1);
      expect(r.macro, isTrue);
    });

    test('every kind round-trips', () {
      for (final k in ControlKind.values) {
        final c = Control(kind: k, name: k.title)..id = 1;
        if (k == ControlKind.points) {
          c
            ..count = 3
            ..points = [
              [0.1, 0.2],
              [0.3, 0.4],
              [0.5, 0.6],
            ]
            ..balls = [Ball(px: '/x1', py: '/y1', minX: 0, maxX: 10)];
        }
        final j = Control.fromJson(c.toJson()).toJson();
        expect(Control.fromJson(j).toJson(), j, reason: k.name);
      }
    });

    test('an edit keeps what a document does not hold', () {
      final pad = Control(kind: ControlKind.points)
        ..id = 3
        ..count = 1
        ..points = [
          [0.25, 0.75],
        ]
        ..showHierarchy = false;
      pad.edit({'count': 2, 'accent': '#FF0000'});
      expect(pad.points, [
        [0.25, 0.75],
        [0.5, 0.5],
      ]);
      expect((pad.accent, pad.showHierarchy), ('#ff0000', false));
      final button = Control(kind: ControlKind.button)
        ..value = 1
        ..targets = [Target(scope: 1, path: '/a', label: 'Desk:/a')];
      button.edit({'name': 'Flash'});
      expect(
        (button.name, button.value, button.targets.single.label),
        ('Flash', 1, 'Desk:/a'),
      );
    });

    test(
      'let go of, a number whose physics says so goes back to its default',
      () {
        final c = Control()
          ..max = 10
          ..def = 2
          ..physics = Physics(mode: Physics.interpolate, home: true);
        final b = Body(1)
          ..pos[0] = 0.9
          ..target[0] = 0.9
          ..hand[0] = true
          ..held = true;
        stepBody(c, b, 0.016);
        expect(b.pos[0], closeTo(0.9, 1e-9), reason: 'the hand holds it');
        b.held = false;
        for (var i = 0; i < 500 && stepBody(c, b, 0.016); i++) {}
        expect(fromUnits(c, b.pos).single, closeTo(2, 0.05));
      },
    );

    test('a group that holds itself is put back on the page', () {
      final a = Control(kind: ControlKind.group)
        ..id = 1
        ..group = 2;
      final b = Control(kind: ControlKind.group)
        ..id = 2
        ..group = 1;
      final c = Control()
        ..id = 3
        ..group = 9;
      tidyGroups([a, b, c]);
      expect((a.group == 0 || b.group == 0, c.group), (true, 0));
    });

    test('numbers out of range are kept within it', () {
      final c = Control.fromJson({
        'kind': 'slider',
        'min': 0,
        'max': 10,
        'value': 99,
        'step': 0.5,
      });
      expect(c.value, 10);
      final bad = Control.fromJson({'kind': 'slider', 'min': 5, 'max': 1});
      expect(bad.max, greaterThan(bad.min));
    });

    test('gesture curve and step', () {
      final c = Control()
        ..min = 0
        ..max = 10
        ..step = 1
        ..curve = 2;
      expect(fromPos(c, 0.5), 3); // 10 * 0.25 = 2.5 -> 3
      expect(toPos(c, 10), 1);
      expect(fmtValue(c, 3), '3');
      expect(fmtNumber(0.5, 0.01, ' %'), '0.50 %');
    });

    test('a macro maps its value to a target range', () {
      final t = Target(scope: 1, path: '/a', outMin: 100, outMax: 0);
      expect(targetValue(t, 0.25), 75);
      expect(targetUnit(t, 75), closeTo(0.25, 1e-9));
    });
  });

  group('Filters', () {
    test('steps round, clamp holds', () {
      final r = FilterRunner();
      final steps = FilterStage(FilterKind.steps)..a = 5;
      expect(r.input(1, [steps.toJson()], 0.3), 0.25);
      final clamp = FilterStage(FilterKind.clamp)
        ..a = 0.2
        ..b = 0.6;
      expect(r.input(2, [clamp.toJson()], 0.9), 0.6);
    });

    test('editing a cached curve or bypass changes the next input', () {
      final runner = FilterRunner();
      addTearDown(runner.clear);
      final curve = FilterStage(FilterKind.curve).toJson();
      final filters = [curve];
      expect(runner.input(1, filters, 0.5), closeTo(0.5, 1e-6));
      curve['curve'][1]['v'] = 0.5;
      expect(runner.input(1, filters, 0.5), closeTo(0.25, 1e-6));
      curve['enabled'] = false;
      expect(runner.input(1, filters, 0.5), closeTo(0.5, 1e-6));
    });

    test('smoothing follows after the hand let go', () {
      final r = FilterRunner();
      final w = FilterStage(FilterKind.weightedAverage)..a = 0.3;
      final first = r.input(1, [w.toJson()], 1.0)!;
      expect(first, lessThanOrEqualTo(1.0));
      var last = first;
      for (var i = 0; i < 100; i++) {
        for (final (id, v) in r.step(0.016)) {
          expect(id, 1);
          last = v;
        }
      }
      expect(last, closeTo(1.0, 0.01));
    });

    test('toggle flips on each press', () {
      final r = FilterRunner();
      final t = FilterStage(FilterKind.toggle).toJson();
      expect(r.input(1, [t], 1), 1);
      expect(r.input(1, [t], 0), 1);
      expect(r.input(1, [t], 1), 0);
    });

    test('a stage is kept within its range', () {
      final cleaned = cleanFilters([
        {'type': 'delay', 'a': 99},
        {'type': 'nope'},
      ]);
      expect(cleaned, hasLength(1));
      expect(cleaned[0]['a'], 10);
    });

    test('a curve is read at a position', () {
      final keys = [AnimKey(t: 0, v: 0, curve: 1), AnimKey(t: 1, v: 1)];
      expect(curveValueAt(keys, 0.5), 0.25);
      expect(curveValueAt(keys, 1), 1);
    });
  });

  group('Physics and layout', () {
    test('a thrown ball bounces and stops', () {
      final c = Control()
        ..physics = Physics(
          mode: Physics.massSpring,
          friction: 4,
          attraction: 200,
          tension: 0,
          wall: 0.5,
        );
      final b = Body(1)
        ..pos[0] = 0.5
        ..target[0] = 1
        ..hand[0] = true
        ..held = true;
      for (var i = 0; i < 30; i++) {
        stepBody(c, b, 0.016);
      }
      b.hand[0] = false;
      b.held = false;
      var moving = true;
      for (var i = 0; i < 2000 && moving; i++) {
        moving = stepBody(c, b, 0.016);
        expect(b.pos[0], inInclusiveRange(0, 1));
      }
      expect(moving, isFalse);
    });

    test('a tile that lands on others pushes them down', () {
      final a = Control()..id = 1, b = Control()..id = 2;
      final pa = Placed(a, 0, 0, 4, 2), pb = Placed(b, 0, 0, 4, 2);
      resolveLayout([pa, pb], [pa]);
      expect(pb.y, 2);
    });

    test('what is not placed flows into the first free place', () {
      final a = Control()
        ..id = 1
        ..gw = 6
        ..gh = 2;
      final b = Control()..id = 2;
      final items = layoutOf([a, b], (_) => (6, 1));
      final pb = items.firstWhere((p) => p.c == b);
      expect((pb.x, pb.y), (6, 0));
    });

    test('pages are the top-level groups', () {
      final g = Control(kind: ControlKind.group, name: 'P')..id = 1;
      final c = Control()
        ..id = 2
        ..group = 1;
      final loose = Control()..id = 3;
      final pages = pagesOf([g, c, loose]);
      expect(pages.map((p) => p.id), [0, 1]);
      expect(pageItems([g, c, loose], 1).map((x) => x.id), [2]);
      expect(pageItems([g, c, loose], 0).map((x) => x.id), [3]);
    });
  });
}
