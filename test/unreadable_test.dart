// The last interface cannot be read: it is kept aside, not written over by the next save.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final text in ['{"format": "oscqontrol", "controls": [', '{"a": 1}']) {
    test('an unreadable interface is kept: $text', () async {
      final dir = await Directory.systemTemp.createTemp('oscqontrol');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
      final app = AppState();
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await app.devices.shutdown();
        await dir.delete(recursive: true);
      });
      final last = File('${dir.path}/last.oscqontrol');
      await last.writeAsString(text);
      await app.load();
      expect(app.loaded, isTrue);
      expect(app.notice, contains('could not be read'));
      await app.saveNow();
      expect(await last.readAsString(), isNot(text));
      final kept = File('${dir.path}/unreadable.oscqontrol');
      expect(await kept.readAsString(), text);
    });
  }
}
