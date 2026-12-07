// The serial numbers of the desktop application. The private key stays with you: keep it out of every repository, and keep a
// copy. Lost, no new serial number can be made for the applications already out; leaked, anyone can make them.
//
//   dart run tool/licence.dart keygen <private key file>          once: makes the key, writes the public one into the app
//   dart run tool/licence.dart issue <private key file> <holder>  a serial number for this holder
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:oscqontrol/core/licence.dart';

const _publicKeyFile = 'lib/state/licence_key.dart';

Never _fail(String why) {
  stderr.writeln(why);
  exit(1);
}

bool _inGit(Directory dir) {
  var d = Directory(dir.resolveSymbolicLinksSync());
  while (true) {
    if (FileSystemEntity.typeSync('${d.path}/.git') !=
        FileSystemEntityType.notFound) {
      return true;
    }
    if (d.parent.path == d.path) return false;
    d = d.parent;
  }
}

Future<void> main(List<String> args) async {
  final root = File.fromUri(Platform.script).parent.parent;
  final source = File('${root.path}/$_publicKeyFile');
  if (args.length == 2 && args[0] == 'keygen') {
    final file = File(args[1]).absolute;
    if (file.existsSync()) _fail('${file.path} exists: not overwritten.');
    if (!file.parent.existsSync()) _fail('No folder ${file.parent.path}');
    if (_inGit(file.parent)) {
      _fail('The private key must not be inside a Git repository.');
    }
    final key = await Ed25519().newKeyPair();
    file.createSync();
    if (!Platform.isWindows) Process.runSync('chmod', ['600', file.path]);
    file.writeAsStringSync(
      '${base64.encode(await key.extractPrivateKeyBytes())}\n',
    );
    final public = base64.encode((await key.extractPublicKey()).bytes);
    source.writeAsStringSync(
      source.readAsStringSync().replaceFirst(
        RegExp(r"const licencePublicKey = '[^']*';"),
        "const licencePublicKey = '$public';",
      ),
    );
    stdout.writeln(
      'Private key: ${file.path} (keep it, and a copy of it, for yourself)',
    );
    stdout.writeln(
      'Public key written into $_publicKeyFile: commit it and build.',
    );
  } else if (args.length == 3 && args[0] == 'issue') {
    final key = await Ed25519().newKeyPairFromSeed(
      base64.decode(File(args[1]).readAsStringSync().trim()),
    );
    final serial = await signLicence(key, args[2]);
    final public = RegExp(r"licencePublicKey = '([^']*)'")
        .firstMatch(source.readAsStringSync())
        ?.group(1);
    if (await readLicence(serial, public ?? '') == null) {
      _fail('This private key is not the one of $_publicKeyFile.');
    }
    stdout.writeln(serial);
  } else {
    _fail(
      'Usage:\n'
      '  dart run tool/licence.dart keygen <private key file>\n'
      '  dart run tool/licence.dart issue <private key file> <holder>',
    );
  }
}
