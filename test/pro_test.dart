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
    for (var i = 0; i < Store.freeWidgets + 4; i++) {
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

  test('free: five widgets, the sixth asks for the unlock', () async {
    final (app, _, id) = await free();
    var asked = 0;
    app.onPaywall = () => asked++;
    for (var i = 0; i < Store.freeWidgets; i++) {
      expect(app.addParam(id, '/p/$i'), isNot(0));
    }
    expect(app.addParam(id, '/p/${Store.freeWidgets}'), 0);
    expect(asked, 1);
    expect(widgets(app), hasLength(Store.freeWidgets));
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
    for (var i = 0; i < Store.freeWidgets; i++) {
      app.addParam(id, '/p/$i');
    }
    app.selected
      ..clear()
      ..addAll(widgets(app).map((c) => c.id));
    app.duplicateSelected();
    expect(widgets(app), hasLength(Store.freeWidgets));
    app.copySelected();
    app.paste();
    expect(widgets(app), hasLength(Store.freeWidgets));
  });

  test(
    'a loaded layout keeps every widget, only the first five answer',
    () async {
      final (app, pro, id) = await free();
      const total = Store.freeWidgets + 3;
      final big = AppState(); // no limit: builds a page past the free limit
      big.store.addPage('Page');
      big.pageId = big.pages.first.id;
      final bid = big.devices.addOscDevice('Plain', '127.0.0.1', 9000);
      for (var i = 0; i < total; i++) {
        big.devices.addPoint(bid, OscPoint(path: '/p/$i'));
        big.addParam(bid, '/p/$i');
      }
      final doc = big.toDocument();

      expect(app.loadDocument(doc), isNull);
      final list = widgets(app);
      expect(list, hasLength(total)); // nothing lost
      for (var i = 0; i < Store.freeWidgets; i++) {
        expect(app.store.isActive(list[i]), isTrue);
      }
      expect(app.store.isActive(list[Store.freeWidgets]), isFalse);
      var asked = 0;
      app.onPaywall = () => asked++;
      app.engine.set(list[Store.freeWidgets], 0.5); // a hand on a locked one
      app.engine.external(list[total - 1], [
        0.5,
      ]); // the network on a locked one
      expect(asked, 1);
      expect(list[Store.freeWidgets].value, isNot(0.5));

      // unlocked: all of them answer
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
    app.store.newView('One');
    // a view saved past the limit (made unlimited), then recalled in the free app
    const total = Store.freeWidgets + 3;
    app.store.widgetLimit = null;
    for (var i = 1; i < total; i++) {
      app.addParam(id, '/p/$i');
    }
    app.store.newView('Many');
    app.store.widgetLimit = Store.freeWidgets;
    expect(app.store.recallView('Many'), isTrue);
    final list = widgets(app);
    expect(list, hasLength(total));
    expect(list.where(app.store.isActive), hasLength(Store.freeWidgets));
  });

  test(
    'unlocked: no limit anywhere, and it stays so without a network',
    () async {
      final file = File('${dir.path}/pro.json');
      final pro = ProState(FakeStore(), file: file);
      await pro.load();
      await pro.buy();
      await Future<void>.delayed(Duration.zero);
      await pro.kept;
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

  test('a purchase is never half written', () async {
    final file = File('${dir.path}/pro.json');
    await file.writeAsString('{"pro":true}');
    final seen = <String>{};
    final pro = ProState(FakeStore(), file: file);
    await pro.buy();
    await Future<void>.delayed(Duration.zero);
    var writing = true;
    final written = pro.kept.whenComplete(() => writing = false);
    while (writing) {
      seen.add(file.readAsStringSync());
      await Future<void>.delayed(Duration.zero);
    }
    await written;
    seen.add(file.readAsStringSync());
    expect(seen, {'{"pro":true}'});
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });
}
