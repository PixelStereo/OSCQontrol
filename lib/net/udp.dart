// One UDP socket for everything Kadran sends (OSC to the devices).
import 'dart:io';
import 'dart:typed_data';

import '../core/osc.dart';

class UdpSender {
  UdpSender._();
  static final UdpSender shared = UdpSender._();

  RawDatagramSocket? _socket;
  Future<void>? _binding;

  Future<void> ensure() => _binding ??= _bind();

  Future<void> _bind() async {
    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    } on Object {
      _binding = null;
      rethrow;
    }
  }

  /// Sends now when the socket is open (false: not yet, or a failure).
  bool send(Uint8List packet, InternetAddress address, int port) {
    final s = _socket;
    if (s == null) {
      ensure();
      return false;
    }
    try {
      return s.send(packet, address, port) > 0;
    } on Object {
      return false;
    }
  }

  bool sendMessage(OscMessage m, InternetAddress address, int port) =>
      send(m.encode(), address, port);

  void close() {
    _socket?.close();
    _socket = null;
    _binding = null;
  }
}

/// A host given as an address or a name, as an address to send to (IPv4 preferred).
Future<InternetAddress?> resolveHost(String host) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return literal;
  try {
    final found = await InternetAddress.lookup(host)
        .timeout(const Duration(seconds: 4));
    if (found.isEmpty) return null;
    return found.firstWhere(
      (a) => a.type == InternetAddressType.IPv4,
      orElse: () => found.first,
    );
  } on Object {
    return null;
  }
}
