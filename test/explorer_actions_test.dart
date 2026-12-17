import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/tree.dart';
import 'package:pxs_flutter/pxs_flutter.dart' show Osc;

RemoteTree namespace() {
  final t = RemoteTree();
  final loaded = t.loadText(
    jsonEncode({
      'FULL_PATH': '/',
      'CONTENTS': {
        // an action: an address with no value
        'fire': {'FULL_PATH': '/fire', 'ACCESS': 2},
        // a plain OSC trigger
        'tap': {'FULL_PATH': '/tap', 'TYPE': 'N', 'ACCESS': 2},
        // Millumin: an action group, whose actions have no TYPE and no value
        'millumin': {
          'FULL_PATH': '/millumin',
          'CONTENTS': {
            'action': {
              'FULL_PATH': '/millumin/action',
              'CONTENTS': {
                'launchNextColumn': {
                  'FULL_PATH': '/millumin/action/launchNextColumn',
                  'ACCESS': 2,
                },
                'displayTestCard': {
                  'FULL_PATH': '/millumin/action/displayTestCard',
                  'ACCESS': 2,
                },
              },
            },
          },
        },
        // two numbers in one message
        'position': {
          'FULL_PATH': '/position',
          'TYPE': 'ff',
          'ACCESS': 3,
          'VALUE': [0.5, 0.25],
          'RANGE': [
            {'MIN': 0, 'MAX': 1},
            {'MIN': 0, 'MAX': 1},
          ],
        },
      },
    }),
  );
  expect(loaded, isTrue);
  return t;
}

void main() {
  test('an address with no value is a button, from its address alone', () {
    final t = namespace();
    expect(t.find('/fire')!.toParamInfo()?.type, ParamType.trigger);
    expect(t.find('/tap')!.toParamInfo()?.type, ParamType.trigger);
  });

  test('Millumin actions are single buttons, and their group is not one', () {
    final t = namespace();
    final next = t.find('/millumin/action/launchNextColumn')!;
    expect(next.toParamInfo()?.type, ParamType.trigger);
    expect(next.isContainer, isFalse);
    final group = t.find('/millumin/action')!;
    expect(group.isContainer, isTrue);
    expect(group.toParamInfo(), isNull);
  });

  test(
    'two numbers in one message are one multi-value node, with two values',
    () {
      final p = namespace().find('/position')!;
      expect(p.isMulti, isTrue);
      expect(p.tags, ['f', 'f']);
      expect(p.children.keys, containsAll(['#1', '#2']));
    },
  );

  test(
    'an action with no TYPE goes out as an OSC message with no argument',
    () {
      final bytes = Osc.encode(
        '/millumin/action/launchNextColumn',
        '',
        const [],
      );
      // the address, then the type tag string: a comma and its padding, and nothing after it
      final comma = bytes.indexOf(0x2C);
      expect(comma, greaterThan(0));
      expect(bytes.sublist(comma), [0x2C, 0, 0, 0]);
    },
  );
}
