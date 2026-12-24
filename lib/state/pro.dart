// The one purchase that unlocks the app: free, a page holds [Store.freeWidgets] widgets; bought, no limit.
// iOS and Android: the store (Apple / Google) does the payment, the receipt and the restore. macOS, Windows and Linux: a signed
// serial number (core/licence.dart), checked in the application. Nothing here talks to a server of ours.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:path_provider/path_provider.dart';

import '../core/licence.dart';
import 'licence_key.dart';

/// The non-consumable product, as created in App Store Connect and in Google Play. An id can never be reused there.
const proProductId = 'OSCQontrolPRO';

/// What the app needs of a store: tests give a fake one.
abstract class ProStore {
  /// true each time the store says the purchase is owned (bought now, or restored).
  Stream<bool> get owned;

  /// Error messages of a purchase that went wrong (not the user cancelling).
  Stream<String> get errors;

  /// The price as the store shows it ("19,00 €"); null when the product cannot be fetched.
  Future<String?> price();

  Future<void> buy();
  Future<void> restore();
  void dispose();
}

/// Apple StoreKit / Google Play Billing, through in_app_purchase.
class PlatformProStore implements ProStore {
  PlatformProStore() {
    _sub = _iap.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) {
        _errors.add('$e');
      },
    );
  }

  final InAppPurchase _iap = InAppPurchase.instance;
  final _owned = StreamController<bool>.broadcast();
  final _errors = StreamController<String>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _product;

  @override
  Stream<bool> get owned => _owned.stream;

  @override
  Stream<String> get errors => _errors.stream;

  void _onPurchases(List<PurchaseDetails> list) {
    for (final p in list) {
      if (p.productID != proProductId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _owned.add(true);
        case PurchaseStatus.error:
          _errors.add(p.error?.message ?? 'The purchase did not go through');
        case PurchaseStatus.pending:
        case PurchaseStatus.canceled:
          break;
      }
      if (p.pendingCompletePurchase) unawaited(_iap.completePurchase(p));
    }
  }

  Future<ProductDetails?> _fetch() async {
    if (_product != null) return _product;
    if (!await _iap.isAvailable()) return null;
    final r = await _iap.queryProductDetails({proProductId});
    return _product = r.productDetails
        .where((d) => d.id == proProductId)
        .firstOrNull;
  }

  @override
  Future<String?> price() async => (await _fetch())?.price;

  @override
  Future<void> buy() async {
    final p = await _fetch();
    if (_errors.isClosed) return;
    if (p == null) {
      _errors.add('The store is not reachable. Try again in a moment.');
      return;
    }
    await _iap.buyNonConsumable(
      purchaseParam: PurchaseParam(productDetails: p),
    );
  }

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  void dispose() {
    _sub?.cancel();
    _owned.close();
    _errors.close();
  }
}

/// The computers: no store, a serial number unlocks the app ([ProState.activate]).
class SerialProStore implements ProStore {
  SerialProStore({this.publicKey = licencePublicKey});

  final String publicKey;

  Future<Licence?> read(String serial) => readLicence(serial, publicKey);

  @override
  Stream<bool> get owned => const Stream.empty();
  @override
  Stream<String> get errors => const Stream.empty();
  @override
  Future<String?> price() async => null;
  @override
  Future<void> buy() async => throw StateError('Enter a serial number.');
  @override
  Future<void> restore() async {}
  @override
  void dispose() {}
}

/// The store of this platform: StoreKit (iOS), Google Play Billing (Android), serial numbers on a computer.
ProStore platformProStore() => Platform.isIOS || Platform.isAndroid
    ? PlatformProStore()
    : SerialProStore();

/// Whether the app is unlocked, kept on the device so that it stays so without a network.
class ProState extends ChangeNotifier {
  ProState(this.store, {this._file}) {
    _sub = store.owned.listen((v) {
      if (v) _unlock();
      busy = false;
      notifyListeners();
    });
    _errSub = store.errors.listen((m) {
      error = m;
      busy = false;
      notifyListeners();
    });
  }

  final ProStore store;
  File? _file;
  StreamSubscription<bool>? _sub;
  StreamSubscription<String>? _errSub;
  Timer? _restoreTimeout;
  bool _disposed = false;

  bool owned = false;
  bool busy = false;
  String? price;
  String? error;

  /// Who the serial number is for (a computer).
  Licence? licence;
  bool get bySerial => store is SerialProStore;

  /// Unlocks with a serial number, and keeps it. false: it is not a valid one.
  Future<bool> activate(String serial) async {
    final s = store;
    if (s is! SerialProStore) return false;
    final read = await s.read(serial);
    if (_disposed) return false;
    if (read == null) {
      error = 'This serial number is not valid.';
      notifyListeners();
      return false;
    }
    licence = read;
    owned = true;
    error = null;
    notifyListeners();
    await _keep({'serial': serial.replaceAll(RegExp(r'\s'), '')});
    return true;
  }

  Future<void> _kept = Future.value();

  /// Done once what was bought is on the disk.
  @visibleForTesting
  Future<void> get kept => _kept;

  /// One after the other: each writes the same file.
  Future<void> _keep(Map<String, Object> o) =>
      _kept = _kept.then((_) => _write(o));

  /// Written beside, then renamed: an app stopped halfway does not lose the purchase.
  Future<void> _write(Map<String, Object> o) async {
    try {
      final f = await _cache();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(o), flush: true);
      await tmp.rename(f.path);
    } on Object catch (e) {
      debugPrint('OSCQontrol: could not keep the purchase: $e');
    }
  }

  Future<File> _cache() async {
    final f = _file;
    if (f != null) return f;
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return _file = File('${dir.path}/pro.json');
  }

  /// Reads what was kept, then asks the store for the price.
  Future<void> load() async {
    try {
      final f = await _cache();
      if (await f.exists()) {
        final o = jsonDecode(await f.readAsString());
        if (_disposed) return;
        final s = store;
        if (s is SerialProStore) {
          // the serial number is checked again at each start
          final serial = o is Map ? o['serial'] : null;
          licence = serial is String ? await s.read(serial) : null;
          if (_disposed) return;
          owned = licence != null;
        } else {
          owned = o is Map && o['pro'] == true;
        }
      }
    } on Object catch (e) {
      debugPrint('OSCQontrol: could not read the purchase: $e');
    }
    if (_disposed) return;
    notifyListeners();
    unawaited(refreshPrice());
  }

  Future<void> refreshPrice() async {
    String? fetchedPrice;
    try {
      fetchedPrice = await store.price();
    } on Object {
      fetchedPrice = null;
    }
    if (_disposed) return;
    price = fetchedPrice;
    notifyListeners();
  }

  void _unlock() {
    if (owned) return;
    owned = true;
    error = null;
    unawaited(_keep({'pro': true}));
  }

  Future<void> buy() async {
    error = null;
    busy = true;
    notifyListeners();
    try {
      await store.buy();
    } on Object catch (e) {
      if (_disposed) return;
      error = '$e';
      busy = false;
      notifyListeners();
    }
  }

  Future<void> restore() async {
    _restoreTimeout?.cancel();
    error = null;
    busy = true;
    notifyListeners();
    try {
      await store.restore();
    } on Object catch (e) {
      if (_disposed) return;
      error = '$e';
    }
    if (_disposed) return;
    // a restore with nothing to restore sends nothing back
    _restoreTimeout?.cancel();
    _restoreTimeout = Timer(const Duration(seconds: 6), () {
      if (busy) {
        busy = false;
        if (!owned) error = 'No purchase to restore on this account.';
        notifyListeners();
      }
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _restoreTimeout?.cancel();
    _sub?.cancel();
    _errSub?.cancel();
    store.dispose();
    super.dispose();
  }
}
