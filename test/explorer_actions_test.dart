import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/tree.dart';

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

  test('two numbers in one message are one multi-value node, with two values', () {
    final p = namespace().find('/position')!;
    expect(p.isMulti, isTrue);
    expect(p.tags, ['f', 'f']);
    expect(p.children.keys, containsAll(['#1', '#2']));
  });
}
