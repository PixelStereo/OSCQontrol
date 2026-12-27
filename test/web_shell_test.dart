import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/net/web_server.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';

typedef Message = Map<String, Object?>;

/// A browser's socket: what it was told is kept.
class Page {
  Page(this.ws) {
    ws.listen((m) => seen.add(jsonDecode(m as String) as Message));
  }

  final WebSocket ws;
  final List<Message> seen = [];

  Future<void> send(Message m) async {
    ws.add(jsonEncode(m));
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }

  Message last(String type) => seen.lastWhere((m) => m['t'] == type);
  bool got(String type) => seen.any((m) => m['t'] == type);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late AppState app;
  late WebServer web;
  late RawDatagramSocket osc;
  late int device;

  setUp(() async {
    osc = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    app = AppState();
    app.store.addPage('Page');
    app.pageId = app.pages.first.id;
    device = app.devices.addOscDevice('Plain', '127.0.0.1', osc.port);
    for (final p in ['/mix/a', '/mix/b', '/mix/c']) {
      app.devices.addPoint(device, OscPoint(path: p));
    }
    web = WebServer(app);
    expect(await web.start(port: 0), isTrue);
  });

  tearDown(() async {
    await web.stop();
    osc.close();
  });

  Future<Page> open({bool shell = false, String query = ''}) async {
    final page = Page(
      await WebSocket.connect('ws://127.0.0.1:${web.port}/ws$query'),
    );
    addTearDown(page.ws.close);
    if (shell) {
      await page.send({'t': 'hello'});
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return page;
  }

  List<Control> widgets() =>
      app.store.controls.where((c) => !c.isGroup).toList();

  test(
    'the front page may frame the controls page, and nothing else may',
    () async {
      final client = HttpClient();
      addTearDown(client.close);
      Future<HttpClientResponse> get(String path) async =>
          (await client.get('127.0.0.1', web.port, path)).close();

      final front = await get('/');
      expect(front.headers.value('x-frame-options'), 'DENY');
      final frontPolicy = front.headers.value('content-security-policy')!;
      expect(frontPolicy, contains("frame-src 'self'"));
      expect(frontPolicy, contains("frame-ancestors 'none'"));
      expect(await utf8.decodeStream(front), contains('id="frame"'));

      final controls = await get('/control');
      expect(controls.headers.value('x-frame-options'), 'SAMEORIGIN');
      expect(
        controls.headers.value('content-security-policy'),
        contains("frame-ancestors 'self'"),
      );
      await controls.drain<void>();
    },
  );

  test('a front page is told the devices and their namespaces', () async {
    final shell = await open(shell: true);
    final list = (shell.last('devices')['list'] as List).cast<Map>();
    expect(list.single['name'], 'Plain');
    expect(list.single['kind'], 'osc');
    final root = shell.last('tree')['root'] as Map;
    final mix = (root['c'] as List).single as Map;
    expect(mix['p'], '/mix');
    final a = (mix['c'] as List).first as Map;
    expect(a['w'], contains('knob'));
    expect(a['r'], [0, 1]);
    expect(shell.got('prefs'), isTrue);
  });

  test('a long file is opened with one message', () async {
    final shell = await open(shell: true);
    final doc = app.toDocument();
    app.store.addPage('Another');
    app.store.changed();
    doc['note'] = 'é' * 200000;
    await shell.send({'t': 'load', 'doc': doc});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(shell.last('say')['text'], 'Interface opened');
    expect(app.pages.map((p) => p.name), isNot(contains('Another')));
    expect(shell.got('controls'), isTrue); // before it said what it is
    expect(shell.seen.where((m) => m['t'] == 'controls'), hasLength(1));
  });

  test('another computer manages nothing without a code', () async {
    await web.stop();
    web = WebServer(app, isLocal: (_) async => false);
    expect(await web.start(port: 0), isTrue);
    final shell = await open(shell: true);
    expect(shell.got('locked'), isTrue);
    expect(shell.got('devices'), isFalse);
    await shell.send({
      't': 'addDevice',
      'kind': 'osc',
      'host': '10.0.0.1',
      'port': 9000,
    });
    expect(app.devices.devices, hasLength(1));

    await web.stop();
    expect(await web.start(port: 0, pin: 'abc123'), isTrue);
    final coded = await open(shell: true, query: '?pin=abc123');
    expect(coded.got('locked'), isFalse);
    expect(coded.got('devices'), isTrue);
  });

  test('this computer is loopback or any address of its own', () {
    final own = [InternetAddress('192.168.1.20'), InternetAddress('fe80::1')];
    for (final a in [
      '127.0.0.1',
      '::1',
      '::ffff:127.0.0.1',
      '192.168.1.20',
      '::ffff:192.168.1.20',
      'fe80::1',
    ]) {
      expect(WebServer.isOwn(InternetAddress(a), own), isTrue, reason: a);
    }
    for (final a in ['192.168.1.21', '::ffff:10.0.0.1', 'fe80::2']) {
      expect(WebServer.isOwn(InternetAddress(a), own), isFalse, reason: a);
    }
  });

  test('the browser cannot touch what protects the page', () async {
    app.prefs
      ..webOn = true
      ..webPin = 'abc123';
    final shell = await open(shell: true);
    await shell.send({
      't': 'setPrefs',
      'prefs': {
        'webOn': false,
        'webPin': '',
        'deviceOn': false,
        'widgets': {'float': 'knob', 'int': 'nonsense'},
        'sizes': {
          'knob': [99, 99],
          'nonsense': [1, 1],
        },
        'inspector': 'onDemand',
        'pages': 'perScreen',
      },
    });
    expect(app.prefs.webOn, isTrue);
    expect(app.prefs.webPin, 'abc123');
    expect(app.prefs.deviceOn, isTrue);
    expect(app.prefs.widgets['float'], 'knob');
    expect(app.prefs.widgets['int'], 'slim');
    expect(app.prefs.sizes, {
      'knob': [12, 40],
    });
    expect(app.prefs.inspectorAlways, isFalse);
    expect(app.prefs.sharedPages, isFalse);
    final page = await open();
    expect(page.last('controls')['inspector'], 'onDemand');
    expect(page.last('controls')['sharedPage'], isFalse);
  });

  test('addresses are put on the page, as one step to undo', () async {
    final shell = await open(shell: true);
    await shell.send({
      't': 'add',
      'targets': [
        {'device': device, 'path': '/mix/a'},
        {'device': device, 'path': '/mix/b'},
      ],
      'page': '${app.pageId}',
    });
    expect(widgets(), hasLength(2));
    await shell.send({'t': 'undo'});
    expect(widgets(), isEmpty);
  });

  test(
    'a drop makes a control, retargets it, then makes it send to two',
    () async {
      final page = await open();
      String data(String path) => jsonEncode([
        {'device': device, 'path': path},
      ]);
      await page.send({
        't': 'drop',
        'data': data('/mix/a'),
        'page': '${app.pageId}',
        'x': 4,
        'y': 2,
      });
      final c = widgets().single;
      expect((c.gx, c.gy), (4, 2));

      await page.send({'t': 'drop', 'data': data('/mix/b'), 'onto': '${c.id}'});
      expect(app.store.byId(c.id)!.boundParam, '/mix/b');

      await page.send({
        't': 'drop',
        'data': data('/mix/c'),
        'onto': '${c.id}',
        'add': true,
      });
      expect(app.store.byId(c.id)!.targets.map((t) => t.path), [
        '/mix/b',
        '/mix/c',
      ]);
    },
  );

  test('a node dropped becomes a group of the page', () async {
    final page = await open();
    await page.send({
      't': 'drop',
      'data': jsonEncode([
        {'device': device, 'path': '/mix', 'node': true, 'as': 'group'},
      ]),
      'page': '${app.pageId}',
    });
    expect(widgets(), hasLength(3));
    expect(app.store.controls.where((c) => c.isGroup), hasLength(2));
  });

  test('a tile is edited, within bounds', () async {
    app.addParam(device, '/mix/a');
    final id = widgets().single.id;
    final page = await open();
    final catalog = page.last('controls')['filters'] as Map;
    expect(catalog['max'], 8);
    expect((catalog['filters'] as List), isNotEmpty);

    await page.send({
      't': 'edit',
      'id': '$id',
      'props': {
        'name': 'x' * 100,
        'widget': 'knob',
        'accent': 'red',
        'min': -1,
        'max': 2,
        'curve': 100,
        'filters': [
          {'type': 'clamp'},
          {'type': 'no such filter'},
        ],
        'physics': {'mode': 2, 'friction': 5},
        'readOnly': true,
      },
    });
    final c = app.store.byId(id)!;
    expect(c.name, hasLength(60));
    expect(c.widget, 'knob');
    expect(c.accent, '');
    expect((c.min, c.max, c.curve), (-1, 2, 10));
    expect(c.ownRange, isTrue);
    expect(c.filters.map((f) => f['type']), ['clamp']);
    expect((c.physics.mode, c.physics.friction), (2, 5));
    expect(c.readOnly, isFalse);
  });

  test('a physics slider shows and sets the physics of its control', () async {
    app.addParam(device, '/mix/a');
    final target = widgets().single.id;
    final page = await open();
    await page.send({'t': 'physicsWidget', 'id': '$target', 'key': 'friction'});
    final view = widgets().last;
    expect(view.physTarget, target);
    expect(view.widget, 'knob');
    await page.send({'t': 'set', 'id': '${view.id}', 'v': 7});
    await page.send({'t': 'rel', 'id': '${view.id}'});
    expect(app.store.byId(target)!.physics.friction, 7);
    expect(app.engine.numbers(app.store.byId(view.id)!), [7]);

    await page.send({'t': 'physicsWidget', 'id': '$target', 'key': 'nonsense'});
    expect(widgets(), hasLength(2));
  });

  test('the filters of a watched tile are told', () async {
    app.addParam(device, '/mix/a');
    final id = widgets().single.id;
    app.update(
      id,
      (c) => c.filters = [
        {'type': 'clamp', 'a': 0.0, 'b': 0.5},
      ],
    );
    final page = await open();
    await page.send({'t': 'watch', 'id': '$id'});
    await page.send({'t': 'set', 'id': '$id', 'v': 0.9});
    await page.send({'t': 'rel', 'id': '$id'});
    final stages = page.last('stages');
    expect(stages['id'], '$id');
    expect(stages['in'], closeTo(0.9, 0.001));
    expect((stages['v'] as List).single, closeTo(0.5, 0.001));
  });

  test('a text control is typed from a browser', () async {
    app.devices.addPoint(device, OscPoint(path: '/mix/name', type: 's'));
    final id = app.addParam(device, '/mix/name');
    final page = await open();
    final wire = (page.last('controls')['list'] as List).cast<Map>().firstWhere(
      (c) => c['id'] == '$id',
    );
    expect(wire['kind'], 'text');
    expect(wire['value'], '');
    await page.send({'t': 'text', 'id': '$id', 'v': 'Drums'});
    expect(app.engine.textOf(app.store.byId(id)!), 'Drums');
    expect((page.last('values')['v'] as Map)['$id'], 'Drums');
  });

  test('the file is saved and opened again', () async {
    app.addParam(device, '/mix/a');
    final shell = await open(shell: true);
    await shell.send({'t': 'save'});
    final doc = shell.last('file')['doc'] as Map;
    expect(doc['format'], 'oscqontrol');

    await shell.send({'t': 'pages', 'op': 'clearAll'});
    expect(widgets(), isEmpty);
    await shell.send({'t': 'load', 'doc': doc});
    expect(widgets(), hasLength(1));
    await shell.send({
      't': 'load',
      'doc': {'format': 'else'},
    });
    expect(widgets(), hasLength(1));
  });
}
