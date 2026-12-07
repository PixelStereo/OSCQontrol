// The serial numbers of the desktop application. A serial is a short document (who it is for, when it was made) signed with
// Ed25519: the application holds the public key only, so it checks a serial without any server, and only the holder of the
// private key can make one (tool/licence.dart). Pure Dart: the tool and the application share this file.
//
//   OSCQ1.<base64url of {"n": holder, "d": "yyyy-mm-dd"}>.<base64url of the signature of "OSCQ1.<payload>">
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

const _version = 'OSCQ1';

class Licence {
  const Licence(this.holder, this.issued);

  final String holder;
  final String issued;
}

String _encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _decode(String text) => base64Url.decode(base64Url.normalize(text));

/// The serial number of [holder], signed with the private key.
Future<String> signLicence(
  SimpleKeyPair key,
  String holder, {
  DateTime? issued,
}) async {
  final day = (issued ?? DateTime.now()).toIso8601String().substring(0, 10);
  final signed =
      '$_version.${_encode(utf8.encode(jsonEncode({'n': holder, 'd': day})))}';
  final signature = await Ed25519().sign(utf8.encode(signed), keyPair: key);
  return '$signed.${_encode(signature.bytes)}';
}

/// What [serial] says, when the private key of [publicKey] (base64) signed it; null otherwise.
Future<Licence?> readLicence(String serial, String publicKey) async {
  try {
    // a serial is long: a mail client or a paste may have broken it over several lines
    final parts = serial.replaceAll(RegExp(r'\s'), '').split('.');
    if (publicKey.isEmpty || parts.length != 3 || parts[0] != _version) {
      return null;
    }
    final valid = await Ed25519().verify(
      utf8.encode('${parts[0]}.${parts[1]}'),
      signature: Signature(
        _decode(parts[2]),
        publicKey: SimplePublicKey(
          base64.decode(publicKey),
          type: KeyPairType.ed25519,
        ),
      ),
    );
    if (!valid) return null;
    final o = jsonDecode(utf8.decode(_decode(parts[1])));
    if (o is! Map || o['n'] is! String || o['d'] is! String) return null;
    return Licence(o['n'] as String, o['d'] as String);
  } on Object {
    return null; // not base64, not JSON, a key or a signature of the wrong size
  }
}
