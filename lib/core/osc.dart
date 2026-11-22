// OSC 1.0 messages and bundles: encode and decode. One argument per type tag (T, F, N and I carry no data
// on the wire, they are true, false and null here); the brackets of an array are kept in [types] only.
import 'dart:convert';
import 'dart:typed_data';

class OscMessage {
  const OscMessage(this.address, [this.types = '', this.args = const []]);

  final String address;
  final String types;
  final List<Object?> args;

  /// The type tags that carry an argument (the brackets of an array left out).
  static List<String> tagsOf(String types) => [
    for (final c in types.split(''))
      if (c != '[' && c != ']') c,
  ];

  Uint8List encode() {
    final out = BytesBuilder(copy: false);
    _string(out, address);
    _string(out, ',$types');
    var k = 0;
    final tags = tagsOf(types);
    for (final tag in tags) {
      final v = k < args.length ? args[k] : null;
      k++;
      switch (tag) {
        case 'i':
          out.add(_int32(_asInt(v)));
        case 'f':
          out.add(_float32(_asDouble(v)));
        case 'd':
          out.add(_float64(_asDouble(v)));
        case 'h':
          out.add(_int64(_asInt(v)));
        case 't':
          out.add(_int64(_asInt(v)));
        case 's':
        case 'S':
          _string(out, v is String ? v : '$v');
        case 'c':
          out.add(
            _int32(v is String && v.isNotEmpty ? v.codeUnitAt(0) : _asInt(v)),
          );
        case 'r':
          out.add(_int32(_asInt(v)));
        case 'b':
          final b = v is Uint8List ? v : Uint8List(0);
          out.add(_int32(b.length));
          out.add(b);
          out.add(Uint8List((4 - b.length % 4) % 4));
        default: // T, F, N, I: nothing follows
          break;
      }
    }
    return out.toBytes();
  }

  /// Every message of a packet (a bundle is opened, nested ones too). A packet that cannot be read gives none.
  static List<OscMessage> decode(Uint8List data) {
    final out = <OscMessage>[];
    try {
      _packet(ByteData.sublistView(data), 0, data.length, out, 0);
    } on Object {
      return const [];
    }
    return out;
  }

  @override
  String toString() => '$address ,$types $args';
}

void _packet(ByteData d, int start, int end, List<OscMessage> out, int depth) {
  if (depth > 8 || end - start < 4) return;
  if (_matches(d, start, '#bundle')) {
    var p = start + 16; // "#bundle\0" and the time tag
    while (p + 4 <= end) {
      final size = d.getInt32(p);
      p += 4;
      if (size <= 0 || p + size > end) return;
      _packet(d, p, p + size, out, depth + 1);
      p += size;
    }
    return;
  }
  final m = _message(d, start, end);
  if (m != null) out.add(m);
}

bool _matches(ByteData d, int at, String s) {
  if (at + s.length > d.lengthInBytes) return false;
  for (var i = 0; i < s.length; i++) {
    if (d.getUint8(at + i) != s.codeUnitAt(i)) return false;
  }
  return true;
}

OscMessage? _message(ByteData d, int start, int end) {
  var p = start;
  String readString() {
    var e = p;
    while (e < end && d.getUint8(e) != 0) {
      e++;
    }
    if (e >= end) throw const FormatException('unterminated string');
    final s = utf8.decode(
      d.buffer.asUint8List(d.offsetInBytes + p, e - p),
      allowMalformed: true,
    );
    p = (e + 4) & ~3; // past the terminator, padded to 4 bytes
    return s;
  }

  final address = readString();
  if (!address.startsWith('/')) return null;
  var types = '';
  if (p < end) {
    final t = readString();
    types = t.startsWith(',') ? t.substring(1) : '';
  }
  final args = <Object?>[];
  for (final tag in OscMessage.tagsOf(types)) {
    switch (tag) {
      case 'i':
      case 'c':
      case 'r':
        args.add(d.getInt32(p));
        p += 4;
      case 'f':
        args.add(d.getFloat32(p));
        p += 4;
      case 'd':
        args.add(d.getFloat64(p));
        p += 8;
      case 'h':
      case 't':
        args.add(d.getInt64(p));
        p += 8;
      case 's':
      case 'S':
        args.add(readString());
      case 'b':
        final n = d.getInt32(p);
        p += 4;
        if (n < 0 || p + n > end) throw const FormatException('bad blob');
        args.add(
          Uint8List.fromList(d.buffer.asUint8List(d.offsetInBytes + p, n)),
        );
        p = (p + n + 3) & ~3;
      case 'T':
        args.add(true);
      case 'F':
        args.add(false);
      default: // N, I
        args.add(null);
    }
  }
  return OscMessage(address, types, args);
}

void _string(BytesBuilder out, String s) {
  final b = utf8.encode(s);
  out.add(b);
  out.add(
    Uint8List(4 - b.length % 4),
  ); // the terminator and the padding, together
}

int _asInt(Object? v) =>
    v is num ? (v.isFinite ? v.round() : 0) : (v is bool ? (v ? 1 : 0) : 0);

double _asDouble(Object? v) =>
    v is num ? v.toDouble() : (v is bool ? (v ? 1.0 : 0.0) : 0.0);

Uint8List _int32(int v) => (ByteData(4)..setInt32(0, v)).buffer.asUint8List();

Uint8List _int64(int v) => (ByteData(8)..setInt64(0, v)).buffer.asUint8List();

Uint8List _float32(double v) =>
    (ByteData(4)..setFloat32(0, v)).buffer.asUint8List();

Uint8List _float64(double v) =>
    (ByteData(8)..setFloat64(0, v)).buffer.asUint8List();
