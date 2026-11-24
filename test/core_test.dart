import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:osckadran/core/control.dart';
import 'package:osckadran/core/filters.dart';
import 'package:osckadran/core/json.dart';
import 'package:osckadran/core/layout.dart';
import 'package:osckadran/core/mapping.dart';
import 'package:osckadran/core/osc.dart';
import 'package:osckadran/core/physics.dart';
import 'package:osckadran/core/tree.dart';

void main() {
  group('OSC', () {
    test('a message round-trips', () {
      final m = OscMessage('/layer/1/opacity', 'ifsTFN', [
        3,
        0.5,
        'héllo',
        true,
        false,
        null,
      ]);
      final d = OscMessage.decode(m.encode());
      expect(d, hasLength(1));
      expect(d[0].address, '/layer/1/opacity');
      expect(d[0].types, 'ifsTFN');
      expect(d[0].args[0], 3);
      expect(d[0].args[1], 0.5);
      expect(d[0].args[2], 'héllo');
      expect(d[0].args[3], true);
      expect(d[0].args[4], false);
      expect(d[0].args[5], isNull);
    });

    test('the encoding is padded to 4 bytes', () {
      final b = const OscMessage('/a', 'f', [1.0]).encode();
      expect(b.length % 4, 0);
      expect(b.length, 4 + 4 + 4); // "/a\0\0" ",f\0\0" float
    });

    test('a bundle is opened', () {
      final a = const OscMessage('/a', 'i', [1]).encode(),
          c = const OscMessage('/b', 'i', [2]).encode();
      final out = BytesBuilder()
        ..add(utf8.encode('#bundle'))
        ..add([0])
        ..add(Uint8List(8));
      for (final m in [a, c]) {
        out.add((ByteData(4)..setInt32(0, m.length)).buffer.asUint8List());
        out.add(m);
      }
      final d = OscMessage.decode(out.toBytes());
      expect(d.map((m) => m.address), ['/a', '/b']);
    });

    test('garbage gives nothing', () {
      expect(OscMessage.decode(Uint8List.fromList([1, 2, 3, 4, 5])), isEmpty);
      expect(OscMessage.decode(Uint8List(0)), isEmpty);
    });
  });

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
      expect(t.find('/layer/xy')!.toParamInfo(), isNull);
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
    test('a Kadran file keeps what it holds', () {
      final text = File('test/fixtures/madmapper.kadran').readAsStringSync();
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
