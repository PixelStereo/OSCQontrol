// A client of an OSCQuery device: reads its namespace over HTTP, listens to the values it pushes (WebSocket LISTEN),
// or polls them, and writes parameters as OSC over UDP.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/json.dart';
import '../core/osc.dart';
import '../core/tree.dart';
import 'udp.dart';

enum ClientState { idle, connecting, ready, failed }

class OscQueryClient {
  OscQueryClient({
    this.onReady,
    this.onFailed,
    this.onTreeChanged,
    this.onValue,
  });

  void Function()? onReady;
  void Function(String reason)? onFailed;
  void Function()? onTreeChanged;
  void Function(String path, List<dynamic> value)? onValue;

  static const _maxListened = 256;
  static const _maxReply = 8 << 20;

  final RemoteTree tree = RemoteTree();
  ClientState state = ClientState.idle;
  String failure = '';
  String hostName = '';
  String host = '';
  int httpPort = 0, oscPort = 0;
  InternetAddress? address;

  final Set<String> _listening = {};
  HttpClient? _http;
  WebSocket? _socket;
  bool _pushes = false;
  Timer? _poll;
  int _generation = 0, _ticks = 0, _slow = 0;
  bool _refreshing = false, _polling = false;

  bool get ready => state == ClientState.ready;

  void close() {
    _generation++;
    _poll?.cancel();
    _poll = null;
    _socket?.close();
    _socket = null;
    _http?.close(force: true);
    _http = null;
    _listening.clear();
    _refreshing = false;
    _polling = false;
    tree.clear();
    _pushes = false;
    state = ClientState.idle;
  }

  void _fail(String reason) {
    if (state == ClientState.failed) return;
    final h = host, p = httpPort;
    close();
    host = h;
    httpPort = p;
    state = ClientState.failed;
    failure = reason;
    onFailed?.call(reason);
  }

  Future<dynamic> _get(String target, {bool tolerateMissing = false}) async {
    final addr = address;
    final client = _http ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    final q = target.contains('?')
        ? target.substring(target.indexOf('?') + 1)
        : null;
    final path = target.contains('?')
        ? target.substring(0, target.indexOf('?'))
        : target;
    final uri = Uri(
      scheme: 'http',
      host: addr?.address ?? host,
      port: httpPort,
      path: path,
      query: q,
    );
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
    final res = await req.close().timeout(const Duration(seconds: 5));
    if (res.statusCode == 204) {
      await res.drain<void>();
      if (tolerateMissing) return null;
      throw const HttpException('no content');
    }
    if (res.statusCode >= 400) {
      await res.drain<void>();
      if (tolerateMissing) return null;
      throw HttpException('HTTP ${res.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 8))) {
      bytes.add(chunk);
      if (bytes.length > _maxReply) {
        throw const HttpException('reply too large');
      }
    }
    return jsonDecode(utf8.decode(bytes.takeBytes(), allowMalformed: true));
  }

  Future<void> open(String host, int httpPort) async {
    close();
    this.host = host;
    this.httpPort = httpPort;
    state = ClientState.connecting;
    final gen = _generation;
    try {
      address = await resolveHost(host);
      if (gen != _generation) return;
      if (address == null) return _fail('Cannot find $host');
      final info = mapOf(await _get('/?HOST_INFO'));
      if (gen != _generation) return;
      hostName = strOf(info['NAME']);
      oscPort = intOf(info['OSC_PORT'], 0);
      final listen = mapOf(info['EXTENSIONS'])['LISTEN'] == true;
      final wsPort = info.containsKey('WS_PORT')
          ? intOf(info['WS_PORT'], httpPort)
          : httpPort;
      if (listen) unawaited(_openSocket(wsPort, gen));
      final root = mapOf(await _get('/'));
      if (gen != _generation) return;
      if (!tree.load(root)) return _fail('Not an OSCQuery tree');
      state = ClientState.ready;
      _poll = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
      unawaited(UdpSender.shared.ensure());
      for (final p in List.of(_listening)) {
        unawaited(_fetchValue(p, gen));
      }
      onReady?.call();
    } on Object catch (e) {
      if (gen != _generation) return;
      _fail(_explain(e));
    }
  }

  static String _explain(Object e) {
    if (e is SocketException) {
      return 'Cannot reach the device (${e.osError?.message ?? e.message})';
    }
    if (e is TimeoutException) return 'The device does not answer';
    if (e is FormatException) return 'Not OSCQuery';
    return '$e';
  }

  Future<void> _openSocket(int port, int gen) async {
    try {
      final ws = await WebSocket.connect('ws://${address!.address}:$port/')
          .timeout(const Duration(seconds: 4));
      if (gen != _generation) {
        unawaited(ws.close());
        return;
      }
      _socket = ws;
      _pushes = true;
      for (final p in _listening) {
        _send({'COMMAND': 'LISTEN', 'DATA': p});
      }
      ws.listen(
        (data) {
          if (gen != _generation) return;
          if (data is List<int>) {
            _onPacket(data is Uint8List ? data : Uint8List.fromList(data));
          } else if (data is String) {
            try {
              final o = mapOf(jsonDecode(data));
              final c = strOf(o['COMMAND']);
              if (c == 'PATH_ADDED' ||
                  c == 'PATH_REMOVED' ||
                  c == 'PATH_RENAMED' ||
                  c == 'PATH_CHANGED') {
                refresh();
              }
            } on Object {
              // not for us
            }
          }
        },
        onDone: () => _pushes = false,
        onError: (Object _) => _pushes = false,
        cancelOnError: true,
      );
    } on Object {
      _pushes = false;
    }
  }

  void _send(Json command) {
    try {
      _socket?.add(jsonEncode(command));
    } on Object {
      _pushes = false;
    }
  }

  void _onPacket(Uint8List packet) {
    for (final m in OscMessage.decode(packet)) {
      final value = toJsonValues(m);
      if (tree.setValue(m.address, value)) onValue?.call(m.address, value);
    }
  }

  Future<void> refresh() async {
    if (state != ClientState.ready || _refreshing) return;
    _refreshing = true;
    final gen = _generation;
    try {
      final doc = mapOf(await _get('/'));
      if (gen != _generation) return;
      final fresh = RemoteTree();
      if (!fresh.load(doc) || fresh.signature == tree.signature) return;
      tree
        ..root = fresh.root
        ..loaded = true;
      onTreeChanged?.call();
      for (final p in List.of(_listening)) {
        unawaited(_fetchValue(p, gen));
      }
    } on Object {
      // the next refresh tries again
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _fetchValue(String path, int gen) async {
    try {
      final v = mapOf(await _get('$path?VALUE', tolerateMissing: true));
      if (gen != _generation) return;
      final value = listOf(v['VALUE']);
      if (value.isEmpty) return;
      final n = tree.find(path);
      if (n == null || _same(n.value, value)) return;
      tree.setValue(path, value);
      onValue?.call(path, value);
    } on Object {
      // a value that did not come: asked again
    }
  }

  static bool _same(List<dynamic> a, List<dynamic> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Hears the changes of this address (and its value now).
  void listen(String path) {
    if (_listening.length >= _maxListened || !_listening.add(path)) return;
    if (_socket != null && _pushes) _send({'COMMAND': 'LISTEN', 'DATA': path});
    if (state == ClientState.ready) unawaited(_fetchValue(path, _generation));
  }

  void ignore(String path) {
    if (!_listening.remove(path)) return;
    if (_socket != null && _pushes) _send({'COMMAND': 'IGNORE', 'DATA': path});
  }

  void _tick() {
    if (state != ClientState.ready) return;
    // A device that pushes is asked more slowly all the same: what it did not push is found
    if (++_ticks % 12 == 0) refresh();
    if (_pushes && ++_slow % 4 != 0) return;
    if (_polling) return;
    _polling = true;
    final gen = _generation;
    () async {
      try {
        for (final p in List.of(_listening)) {
          if (gen != _generation) break;
          await _fetchValue(p, gen);
        }
      } finally {
        _polling = false;
      }
    }();
  }

  /// Writes a parameter as OSC over UDP. false: not ready, not writable, or not sent.
  bool write(String path, List<dynamic> values) {
    final n = tree.find(path);
    final addr = address;
    if (state != ClientState.ready ||
        n == null ||
        n.type.isEmpty ||
        addr == null ||
        oscPort == 0) {
      return false;
    }
    if (n.access != 0 && n.access & 2 == 0) return false;
    if (n.type != 'N' && values.length != OscMessage.tagsOf(n.type).length) {
      return false;
    }
    final sent = UdpSender.shared.sendMessage(
      toMessage(n, values),
      addr,
      oscPort,
    );
    if (sent && n.access & 1 != 0) {
      tree.setValue(
        path,
        values,
      ); // what it holds now, as far as this client knows
    }
    return sent;
  }

  static List<dynamic> toJsonValues(OscMessage m) => [
    for (final v in m.args) v is Uint8List ? null : v,
  ];

  static OscMessage toMessage(RemoteNode n, List<dynamic> values) {
    if (n.type == 'N') return OscMessage(n.path, 'N', const [null]);
    final tags = OscMessage.tagsOf(n.type);
    final types = StringBuffer();
    final args = <Object?>[];
    for (var k = 0; k < tags.length; k++) {
      final tag = tags[k];
      final v = k < values.length ? values[k] : null;
      if (tag == 'T' || tag == 'F') {
        final on = v is bool ? v : (v is num && v != 0);
        types.write(on ? 'T' : 'F');
        args.add(on);
      } else if (tag == 's') {
        types.write('s');
        args.add('${v ?? ''}');
      } else if (tag == 'i' || tag == 'h') {
        types.write(tag);
        args.add(v is num ? v.round() : 0);
      } else {
        types.write(tag);
        args.add(v is num ? v.toDouble() : 0.0);
      }
    }
    return OscMessage(n.path, types.toString(), args);
  }
}
