import 'dart:convert';
import 'dart:typed_data';

Uint8List _oscString(String value) {
  final raw = <int>[...utf8.encode(value), 0];
  final paddedLength = (raw.length + 3) & ~3;
  return Uint8List.fromList([...raw, ...List<int>.filled(paddedLength - raw.length, 0)]);
}

Uint8List encodeOscMessage({
  required String address,
  required String type,
  required Object? value,
}) {
  final builder = BytesBuilder(copy: false)
    ..add(_oscString(address))
    ..add(_oscString(',$type'));

  switch (type) {
    case 'f':
      final bytes = ByteData(4)..setFloat32(0, (value as num).toDouble(), Endian.big);
      builder.add(bytes.buffer.asUint8List());
    case 'i':
      final bytes = ByteData(4)..setInt32(0, (value as num).round(), Endian.big);
      builder.add(bytes.buffer.asUint8List());
    case 's':
      builder.add(_oscString(value?.toString() ?? ''));
    case 'T':
    case 'F':
      break;
    default:
      throw UnsupportedError('Unsupported OSC type: $type');
  }
  return builder.takeBytes();
}

Object? decodeOscMessage(List<int> packet) {
  if (packet.length < 8 || String.fromCharCodes(packet.take(8)) == '#bundle\u0000') {
    return null;
  }

  var offset = 0;
  String readString() {
    final start = offset;
    while (offset < packet.length && packet[offset] != 0) {
      offset++;
    }
    if (offset >= packet.length) {
      throw const FormatException('Invalid OSC string');
    }
    final value = utf8.decode(packet.sublist(start, offset), allowMalformed: false);
    offset = (offset + 4) & ~3;
    return value;
  }

  try {
    final address = readString();
    final tags = readString();
    if (address.isEmpty || !address.startsWith('/') || tags.length < 2) return null;
    switch (tags[1]) {
      case 'T':
        return {'address': address, 'value': true};
      case 'F':
        return {'address': address, 'value': false};
      case 's':
        return {'address': address, 'value': readString()};
      case 'f':
      case 'i':
        if (offset + 4 > packet.length) return null;
        final data = ByteData.sublistView(Uint8List.fromList(packet), offset, offset + 4);
        final value = tags[1] == 'f'
            ? data.getFloat32(0, Endian.big)
            : data.getInt32(0, Endian.big);
        return {'address': address, 'value': value};
      default:
        return null;
    }
  } on FormatException {
    return null;
  }
}
