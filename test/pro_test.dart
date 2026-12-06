import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/control.dart';
import 'package:oscqontrol/state/app_state.dart';
import 'package:oscqontrol/state/devices.dart';
import 'package:oscqontrol/state/pro.dart';
import 'package:oscqontrol/state/store.dart';

class FakeStore implements ProStore {
  FakeStore({this.pendingPrice});

  final Future<String?>? pendingPrice;
  final _owned = StreamController<bool>.broadcast();
  final _errors = StreamController<String>.broadcast();

  @override
  Stream<bool> get owned => _owned.stream;
  @override
  Stream<String> get errors => _errors.stream;
  @override
  Future<String?> price() => pendingPrice ?? Future.value('19,00 €');
  @override
  Future<void> buy() async => _owned.add(true);
  @override
  Future<void> restore() async {}
  @override
  void dispose() {}
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('oscqontrol_pro'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(AppState, ProState, int)> free() async {
    final pro = ProState(FakeStore(), file: File('${dir.path}/pro.json'));
    await pro.load();
    final app = AppState(pro: pro);
    app.store.addPage('Page');
    app.pageId = app.pages.first.id;
    final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
    for (var i = 0; i < 6; i++) {
      app.devices.addPoint(id, OscPoint(path: '/p/$i'));
    }
    return (app, pro, id);
  }

  List<Control> widgets(AppState app) => [
    for (final c in app.store.controls)
      if (!c.isGroup) c,
  ];

  test('a price response after disposal is ignored', () async {
    final response = Completer<String?>();
    final pro = ProState(FakeStore(pendingPrice: response.future));
    final refresh = pro.refreshPrice();

    pro.dispose();
    response.complete('19,00 €');

    await refresh;
    expect(pro.price, isNull);
  });

  test('a price failure after disposal is ignored', () async {
    final response = Completer<String?>();
    final pro = ProState(FakeStore(pendingPrice: response.future))
      ..price = '19,00 €';
    final refresh = pro.refreshPrice();

    pro.dispose();
    response.completeError(StateError('Store unavailable'));

    await refresh;
    expect(pro.price, '19,00 €');
  });

  test('free: two widgets, the third asks for the unlock', () async {
    final (app, _, id) = await free();
    var asked = 0;
    app.onPaywall = () => asked++;
    expect(app.addParam(id, '/p/0'), isNot(0));
    expect(app.addParam(id, '/p/1'), isNot(0));
    expect(app.addParam(id, '/p/2'), 0);
    expect(asked, 1);
    expect(widgets(app), hasLength(2));
  });

  test('free: a node is added whole or not at all', () async {
    final (app, _, id) = await free();
    var asked = 0;
    app.onPaywall = () => asked++;
    expect(app.addNode(id, '/p', asPage: false), 0);
    expect(asked, 1);
    expect(
      app.store.controls.where((c) => c.isGroup),
      hasLength(1),
    ); // no section made
    expect(widgets(app), isEmpty);
  });

  test('free: duplicate and paste are held to the limit', () async {
    final (app, _, id) = await free();
    app.addParam(id, '/p/0');
    app.addParam(id, '/p/1');
    app.selected
      ..clear()
      ..addAll(widgets(app).map((c) => c.id));
    app.duplicateSelected();
    expect(widgets(app), hasLength(2));
    app.copySelected();
    app.paste();
    expect(widgets(app), hasLength(2));
  });

  test(
    'a loaded layout keeps every widget, only the first two answer',
    () async {
      final (app, pro, id) = await free();
      final big = AppState(); // no limit: builds a page of five
      big.store.addPage('Page');
      big.pageId = big.pages.first.id;
      final bid = big.devices.addOscDevice('Plain', '127.0.0.1', 9000);
      for (var i = 0; i < 5; i++) {
        big.devices.addPoint(bid, OscPoint(path: '/p/$i'));
        big.addParam(bid, '/p/$i');
      }
      final doc = big.toDocument();

      expect(app.loadDocument(doc), isNull);
      final list = widgets(app);
      expect(list, hasLength(5)); // nothing lost
      expect(app.store.isActive(list[0]), isTrue);
      expect(app.store.isActive(list[1]), isTrue);
      expect(app.store.isActive(list[2]), isFalse);
      var asked = 0;
      app.onPaywall = () => asked++;
      app.engine.set(list[3], 0.5); // a hand on a locked one
      app.engine.external(list[4], [0.5]); // the network on a locked one
      expect(asked, 1);
      expect(list[3].value, isNot(0.5));

      // unlocked: all five answer
      await pro.buy();
      await Future<void>.delayed(Duration.zero);
      expect(pro.owned, isTrue);
      expect(app.unlocked, isTrue);
      for (final c in widgets(app)) {
        expect(app.store.isActive(c), isTrue);
      }
      expect(id, isNonZero);
    },
  );

  test('a recalled view past the limit is locked the same way', () async {
    final (app, _, id) = await free();
    app.addParam(id, '/p/0');
    app.store.newView('Two');
    // a view saved with five widgets (made unlimited), then recalled in the free app
    app.store.widgetLimit = null;
    for (var i = 1; i < 5; i++) {
      app.addParam(id, '/p/$i');
    }
    app.store.newView('Five');
    app.store.widgetLimit = Store.freeWidgets;
    expect(app.store.recallView('Five'), isTrue);
    final list = widgets(app);
    expect(list, hasLength(5));
    expect(list.where(app.store.isActive), hasLength(2));
  });

  test(
    'unlocked: no limit anywhere, and it stays so without a network',
    () async {
      final file = File('${dir.path}/pro.json');
      final pro = ProState(FakeStore(), file: file);
      await pro.load();
      await pro.buy();
      await Future<void>.delayed(Duration.zero);
      final app = AppState(pro: pro);
      app.store.addPage('Page');
      app.pageId = app.pages.first.id;
      final id = app.devices.addOscDevice('Plain', '127.0.0.1', 9000);
      for (var i = 0; i < 6; i++) {
        app.devices.addPoint(id, OscPoint(path: '/p/$i'));
        expect(app.addParam(id, '/p/$i'), isNot(0));
      }
      expect(widgets(app), hasLength(6));
      expect(app.addNode(id, '/p', asPage: true), greaterThan(0));

      // a new launch with a store that says nothing: the kept purchase still unlocks
      final again = ProState(FakeStore(), file: file);
      await again.load();
      expect(again.owned, isTrue);
      expect(AppState(pro: again).store.widgetLimit, isNull);
    },
  );
}
