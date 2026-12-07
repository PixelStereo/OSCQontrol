import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oscqontrol/core/licence.dart';
import 'package:oscqontrol/state/pro.dart';

void main() {
  // a key of the test's own: no private key is ever in the repository
  late SimpleKeyPair key;
  late String public;
  late Directory dir;

  setUp(() async {
    key = await Ed25519().newKeyPair();
    public = base64.encode((await key.extractPublicKey()).bytes);
    dir = Directory.systemTemp.createTempSync('oscqontrol_licence');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a signed serial number says who it is for', () async {
    final serial = await signLicence(
      key,
      'Zoé Martin',
      issued: DateTime(2026, 12, 7),
    );
    final licence = await readLicence(serial, public);
    expect(licence!.holder, 'Zoé Martin');
    expect(licence.issued, '2026-12-07');
    // pasted over several lines
    final broken = '  ${serial.substring(0, 20)}\n${serial.substring(20)} ';
    expect(await readLicence(broken, public), isNotNull);
  });

  test('an altered, foreign or meaningless serial number is refused', () async {
    final serial = await signLicence(key, 'A');
    final parts = serial.split('.');
    final other = await signLicence(key, 'B');
    expect(
      await readLicence(
        '${parts[0]}.${other.split('.')[1]}.${parts[2]}',
        public,
      ),
      isNull,
    );
    final stranger = await signLicence(await Ed25519().newKeyPair(), 'A');
    expect(await readLicence(stranger, public), isNull);
    expect(await readLicence(serial, ''), isNull);
    for (final junk in ['', 'OSCQ1', 'OSCQ1..', 'OSCQ1.@@.@@', 'x.y.z']) {
      expect(await readLicence(junk, public), isNull, reason: junk);
    }
  });

  test('a computer is unlocked by its serial number, and stays so', () async {
    final file = File('${dir.path}/pro.json');
    final pro = ProState(SerialProStore(publicKey: public), file: file);
    await pro.load();
    expect(pro.bySerial, isTrue);
    expect(await pro.activate('OSCQ1.no.no'), isFalse);
    expect(pro.owned, isFalse);
    expect(pro.error, isNotNull);

    expect(await pro.activate(await signLicence(key, 'Studio')), isTrue);
    expect(pro.owned, isTrue);

    final next = ProState(SerialProStore(publicKey: public), file: file);
    await next.load();
    expect(next.owned, isTrue);
    expect(next.licence!.holder, 'Studio');
    pro.dispose();
    next.dispose();
  });

  test('a flag written by hand does not unlock a computer', () async {
    final file = File('${dir.path}/pro.json')
      ..writeAsStringSync('{"pro":true}');
    final pro = ProState(SerialProStore(publicKey: public), file: file);
    await pro.load();
    expect(pro.owned, isFalse);
    pro.dispose();
  });
}
