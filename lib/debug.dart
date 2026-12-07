// Debug builds only: set the app up from the environment, to look at a screen without touching it
// (OSCQONTROL_DEMO=1 builds a page from tool/fake_device.dart; OSCQONTROL_DEMO=osc builds one for a plain OSC device on 127.0.0.1:9000; OSCQONTROL_EDIT=1, OSCQONTROL_SELECT=<n> select the nth control).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'core/control.dart';
import 'state/app_state.dart';
import 'state/devices.dart';

Future<void> debugSetup(AppState app) async {
  if (!kDebugMode) return;
  final env = Platform.environment;
  await Future<void>.delayed(const Duration(milliseconds: 600));
  if (env['OSCQONTROL_DEMO'] == 'osc') {
    final id = app.devices.addOscDevice('Plain OSC', '127.0.0.1', 9000);
    for (final (path, type, max) in [
      ('/fader', 'f', 1.0),
      ('/knob', 'f', 1.0),
      ('/vfader', 'f', 1.0),
      ('/x', 'f', 1.0),
      ('/y', 'f', 1.0),
      ('/switch', 'T', 1.0),
      ('/go', 'N', 1.0),
    ]) {
      app.devices.addPoint(id, OscPoint(path: path, type: type, max: max));
    }
    app.store.controls.clear();
    final p1 = app.addPage('Plain');
    app.pageId = p1;
    app.addParam(id, '/fader', widget: 'fader', page: p1);
    app.addParam(id, '/knob', widget: 'knob', page: p1);
    app.addParam(id, '/vfader', widget: 'vfader', page: p1);
    app.addPad(id, '/x', '/y', page: p1);
    app.addParam(id, '/switch', page: p1);
    app.addParam(id, '/go', page: p1);
    app.showPage(p1);
  }
  if (env['OSCQONTROL_DEMO'] == '1') {
    final id = app.devices.addDevice('Fake Media Server', '127.0.0.1', 5678);
    app.devices.device(id)?.online = true;
    app.devices.open(id);
    for (
      var i = 0;
      i < 100 && app.devices.device(id)?.state != DeviceState.ready;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    app.store.controls.clear();
    app.store.views.clear();
    final p1 = app.addPage('Layer 1');
    app.addParam(id, '/layer/1/opacity', widget: 'fader', page: p1);
    app.addParam(id, '/layer/1/enable', page: p1);
    app.addParam(id, '/layer/1/blend', page: p1);
    app.addParam(id, '/layer/1/speed', widget: 'knob', page: p1);
    app.addParam(id, '/layer/1/rotate', widget: 'vfader', page: p1);
    app.addPad(id, '/layer/1/position/x', '/layer/1/position/y', page: p1);
    app.addParam(id, '/audio/peak', page: p1);
    app.addParam(id, '/audio/bpm', page: p1);
    app.addParam(id, '/show/go', page: p1);
    app.addMacro(
      [(id, '/layer/1/opacity'), (id, '/layer/2/opacity')],
      'slider',
      page: p1,
    );
    final p2 = app.addPage('Layer 2');
    app.pageId = p2;
    app.addNode(id, '/layer/2', asPage: false);
    app.store.newView('Opening');
    app.showPage(p1);
  }
  if (env['OSCQONTROL_EDIT'] == '1') {
    app.setEditing(true);
    final n = int.tryParse(env['OSCQONTROL_SELECT'] ?? '');
    if (n != null) {
      final items = app.store.controls
          .where((c) => c.group == app.pageId && c.kind != ControlKind.group)
          .toList();
      if (n < items.length) app.select(items[n].id);
    }
  }
}
