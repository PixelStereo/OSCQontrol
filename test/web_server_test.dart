import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/net/web_server.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real sockets: the test binding answers every HTTP request with a 400

  late AppState app;
  late WebServer web;
  late RawDatagramSocket osc; // the device the page ends up writing to
  late int deviceId;

  setUp(() async {
    osc = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    app = AppState();
    app.store.addPage('Page');
    app.pageId = app.pages.first.id;
    deviceId = app.devices.addOscDevice('Plain', '127.0.0.1', osc.port);
    app.devices.addPoint(deviceId, OscPoint(path: '/p/0'));
    app.addParam(deviceId, '/p/0');
    web = WebServer(app);
  });

  tearDown(() async {
    await web.stop();
    osc.close();
  });

  Future<(WebSocket, Stream<Map<String, Object?>>)> connect(
    String query, {
    Map<String, Object>? headers,
  }) async {
    final ws = await WebSocket.connect(
      'ws://127.0.0.1:${web.port}/ws$query',
      headers: headers,
    );
    final messages = ws
        .map((m) => jsonDecode(m as String) as Map<String, Object?>)
        .asBroadcastStream();
    return (ws, messages);
  }

  test('serves the page and says whether a code is asked', () async {
    expect(await web.start(port: 0), isTrue);
    final client = HttpClient();
    addTearDown(client.close);
    final page = await (await client.get('127.0.0.1', web.port, '/')).close();
    expect(page.statusCode, 200);
    expect(page.headers.value('content-security-policy'), contains('sha256-'));
    final html = await utf8.decodeStream(page);
    expect(html, contains('<title>OSCQontrol</title>'));
    expect(html, isNot(contains('NyxMap')));

    final info = await (await client.get(
      '127.0.0.1',
      web.port,
      '/info',
    )).close();
    expect(jsonDecode(await utf8.decodeStream(info)), {'pin': false});
    final nothing = await (await client.get(
      '127.0.0.1',
      web.port,
      '/nothing',
    )).close();
    expect(nothing.statusCode, 404);
  });

  test('tells the controls, then moves one through the engine', () async {
    expect(await web.start(port: 0), isTrue);
    final (ws, messages) = await connect('');
    addTearDown(ws.close);

    final hello = await messages.first;
    expect(hello['t'], 'controls');
    expect(hello['page'], '${app.pageId}');
    final list = (hello['list'] as List).cast<Map<String, Object?>>();
    final slider = list.firstWhere((c) => c['kind'] == 'slider');
    expect(slider['key'], isNotEmpty);
    expect(slider['value'], isA<num>());

    // the page sets it: the device receives an OSC message for /p/0
    final received = Completer<List<int>>();
    osc.listen((e) {
      if (e == RawSocketEvent.read && !received.isCompleted) {
        final d = osc.receive();
        if (d != null) received.complete(d.data);
      }
    });
    ws.add(jsonEncode({'t': 'set', 'id': slider['id'], 'v': 0.75}));
    final packet = await received.future.timeout(const Duration(seconds: 3));
    expect(utf8.decode(packet.takeWhile((b) => b != 0).toList()), '/p/0');

    // and the value comes back to the page
    final changed = await messages
        .firstWhere((m) => m['t'] == 'values')
        .timeout(const Duration(seconds: 3));
    final v = (changed['v'] as Map)[slider['id']];
    expect(v, closeTo(0.75, 0.01));

    ws.add(jsonEncode({'t': 'rel', 'id': slider['id']}));
  });

  Future<void> until(bool Function() ok) async {
    final end = DateTime.now().add(const Duration(seconds: 3));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('timed out');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('a button held by a page that goes is let go', () async {
    final button = Control(kind: ControlKind.button, name: 'Flash');
    app.store.add(button, page: app.pageId);
    app.store.changed();
    expect(await web.start(port: 0), isTrue);
    final (one, m1) = await connect('');
    final (two, m2) = await connect('');
    await Future.wait([m1.first, m2.first]);
    final down = jsonEncode({'t': 'set', 'id': '${button.id}', 'v': 1});
    one.add(down);
    two.add(down);
    await until(() => app.engine.isPressed(button.id));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await one.close();
    await until(() => web.clientCount == 1);
    expect(app.engine.isPressed(button.id), isTrue, reason: 'the other holds');
    await two.close();
    await until(() => !app.engine.isPressed(button.id));
  });

  test('past the budget, the last word on a control is still taken', () async {
    final fader = Control(name: 'Level')..widget = 'fader';
    final button = Control(kind: ControlKind.button, name: 'Flash');
    app.store.add(fader, page: app.pageId);
    app.store.add(button, page: app.pageId);
    app.store.changed();
    expect(await web.start(port: 0), isTrue);
    final (ws, messages) = await connect('');
    addTearDown(ws.close);
    await messages.first;
    void say(Object o) => ws.add(jsonEncode(o));
    say({'t': 'set', 'id': '${button.id}', 'v': 1});
    // what a phone kept while the network was away, all at once
    for (var i = 0; i < 600; i++) {
      say({'t': 'set', 'id': '${fader.id}', 'v': i / 1000});
    }
    say({'t': 'set', 'id': '${fader.id}', 'v': 0.9});
    say({'t': 'rel', 'id': '${fader.id}'});
    say({'t': 'set', 'id': '${button.id}', 'v': 0});
    say({'t': 'rel', 'id': '${button.id}'});
    await until(
      () =>
          (app.engine.raw(fader).first - 0.9).abs() < 1e-6 &&
          !app.engine.isPressed(button.id) &&
          !app.engine.isPressed(fader.id),
    );
  });

  test(
    'refuses a wrong code and another origin, accepts the right one',
    () async {
      expect(await web.start(port: 0, pin: 'abc123'), isTrue);

      await expectLater(
        WebSocket.connect('ws://127.0.0.1:${web.port}/ws'),
        throwsA(isA<WebSocketException>()),
      );
      await expectLater(
        WebSocket.connect('ws://127.0.0.1:${web.port}/ws?pin=nope'),
        throwsA(isA<WebSocketException>()),
      );
      await expectLater(
        WebSocket.connect(
          'ws://127.0.0.1:${web.port}/ws?pin=abc123',
          headers: {'origin': 'http://evil.example'},
        ),
        throwsA(isA<WebSocketException>()),
      );
      final (ws, messages) = await connect(
        '?pin=abc123',
        headers: {'origin': 'http://127.0.0.1:${web.port}'},
      );
      addTearDown(ws.close);
      expect((await messages.first)['t'], 'controls');
    },
  );

  test('a page of another name reaches nothing (DNS rebinding)', () async {
    expect(await web.start(port: 0), isTrue);
    for (final (host, open) in [
      ('evil.example', false),
      ('x.local.evil.example', false),
      ('my-mac.local:47800', true),
      ('192.168.1.20:47800', true),
    ]) {
      final asked = WebSocket.connect(
        'ws://127.0.0.1:${web.port}/ws',
        headers: {'host': host, 'origin': 'http://$host'},
      );
      if (open) {
        await (await asked).close();
      } else {
        await expectLater(asked, throwsA(isA<WebSocketException>()));
      }
    }
  });

  test('a computer that keeps giving wrong codes waits', () async {
    expect(await web.start(port: 0, pin: 'abc123'), isTrue);
    for (var i = 0; i < 8; i++) {
      await expectLater(
        connect('?pin=nope'),
        throwsA(isA<WebSocketException>()),
      );
    }
    await expectLater(
      connect('?pin=abc123'),
      throwsA(isA<WebSocketException>()),
    );
  });

  test('a tile is edited from the page, within bounds, and undone', () async {
    final c = app.store.controls.firstWhere(
      (c) => c.kind == ControlKind.slider,
    );
    c.showName = false;
    expect(await web.start(port: 0), isTrue);
    final (ws, messages) = await connect('');
    addTearDown(ws.close);
    final lists = <Map<String, Object?>>[];
    messages.listen((m) {
      if (m['t'] == 'controls') lists.add(m);
    });
    await until(() => lists.isNotEmpty);
    expect(lists.first['filters'], isNotEmpty);
    final before = c.name;
    ws.add(
      jsonEncode({
        't': 'edit',
        'id': '${c.id}',
        'props': {
          'name': 'Fog',
          'curve': 99,
          'physics': {'mode': 2, 'home': true, 'friction': 1000},
        },
      }),
    );
    await until(() => lists.length > 1);
    final now = app.store.byId(c.id)!;
    expect((now.name, now.curve, now.showName), ('Fog', 10, false));
    expect((now.physics.home, now.physics.friction), (true, 30));
    final told = (lists.last['list'] as List).cast<Map<String, Object?>>();
    expect(told.firstWhere((o) => o['id'] == '${c.id}')['name'], 'Fog');
    app.undo();
    expect(app.store.byId(c.id)!.name, before);
  });

  test('the web page is off until the user turns it on', () {
    expect(Prefs().webOn, isFalse);
    expect(Prefs.fromJson(const {}).webOn, isFalse);
  });

  test('a code of the wrong shape does not start the server', () async {
    expect(await web.start(port: 0, pin: 'no'), isFalse);
    expect(web.running, isFalse);
    expect(WebServer.pinValid('abc123'), isTrue);
    expect(WebServer.pinValid('with space'), isFalse);
  });

  test('the free limit holds for a browser too', () async {
    // five widgets fill the free app: a sixth control is not played, from a finger or a page
    app.store.widgetLimit = 1;
    app.devices.addPoint(deviceId, OscPoint(path: '/p/1'));
    app.store.widgetLimit = null;
    app.addParam(deviceId, '/p/1');
    app.store.widgetLimit = 1;
    var asked = 0;
    app.onPaywall = () => asked++;
    expect(await web.start(port: 0), isTrue);
    final (ws, messages) = await connect('');
    addTearDown(ws.close);
    final hello = await messages.first;
    final list = (hello['list'] as List).cast<Map<String, Object?>>();
    final second = list.where((c) => c['kind'] == 'slider').last;
    ws.add(jsonEncode({'t': 'set', 'id': second['id'], 'v': 0.5}));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(asked, greaterThan(0));
  });

  test('the page lays out, removes and undoes', () async {
    expect(await web.start(port: 0), isTrue);
    final (ws, messages) = await connect('');
    addTearDown(ws.close);
    final seen = <Map<String, Object?>>[];
    messages.listen(seen.add);
    final hello = await messages.first;
    final list = (hello['list'] as List).cast<Map<String, Object?>>();
    final slider = list.firstWhere((c) => c['kind'] == 'slider');
    final id = int.parse(slider['id']! as String);

    ws.add(
      jsonEncode({
        't': 'layout',
        'items': {
          '$id': {'x': 3, 'y': 2, 'w': 4, 'h': 2},
        },
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final moved = app.store.byId(id)!;
    expect((moved.gx, moved.gy, moved.gw, moved.gh), (3, 2, 4, 2));

    ws.add(jsonEncode({'t': 'remove', 'id': '$id'}));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(app.store.byId(id), isNull);

    // the list was told again, without it
    final lists = seen.where((m) => m['t'] == 'controls').toList();
    expect(lists.length, greaterThan(1));
    expect(
      (lists.last['list'] as List).any((c) => (c as Map)['id'] == '$id'),
      isFalse,
    );

    ws.add(jsonEncode({'t': 'undo'}));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(app.store.byId(id), isNotNull);
  });
}
