// The version the application shows is the one of pubspec.yaml, which the release tag must match.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/ui/sheets.dart';

void main() {
  test('the shown version is the version of pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':').last.trim().split('+').first, kVersion);
  });
}
