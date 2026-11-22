import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:motion_core/motion_core.dart';

void main() => runApp(const KadranApp());

class KadranApp extends StatelessWidget {
  const KadranApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Kadran Motion',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFC7F36B),
            brightness: Brightness.dark,
            surface: const Color(0xFF111719),
          ),
          scaffoldBackgroundColor: const Color(0xFF090D0E),
          useMaterial3: true,
        ),
        home: const MotionSenderPage(),
      );
}

class MotionSenderPage extends StatefulWidget {
  const MotionSenderPage({super.key});

  @override
  State<MotionSenderPage> createState() => _MotionSenderPageState();
}

class _MotionSenderPageState extends State<MotionSenderPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController(text: '8000');
  final _sender = OscUdpSender();

  StreamSubscription<MotionData>? _motionSubscription;
  MotionData? _motion;
  String? _error;
  bool _sending = false;
  bool _sendInProgress = false;
  int _sent = 0;

  Future<void> _start() async {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    if (host.isEmpty) {
      setState(() => _error = 'Enter the receiver IP address or host name.');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = 'Enter a UDP port from 1 to 65535.');
      return;
    }

    setState(() {
      _error = null;
      _sent = 0;
    });
    try {
      if (!await MotionCore.isAvailable()) {
        setState(() => _error = 'Motion sensors are not available on this device.');
        return;
      }
      await MotionCore.configure(
        referenceFrame: AttitudeReferenceFrame.magneticNorthZVertical,
        updateInterval: const Duration(milliseconds: 33),
        showsCalibrationDisplay: false,
      );
      _motionSubscription = MotionCore.motionStream.listen(
        (data) {
          if (!mounted) return;
          setState(() => _motion = data);
          unawaited(_send(data, host, port));
        },
        onError: (Object error) {
          if (mounted) setState(() => _error = 'Motion sensor error: $error');
          unawaited(_stop());
        },
      );
      setState(() => _sending = true);
    } catch (error) {
      setState(() => _error = 'Could not start motion tracking: $error');
      await _stop();
    }
  }

  Future<void> _send(MotionData data, String host, int port) async {
    if (_sendInProgress) return;
    _sendInProgress = true;
    try {
      await _sender.send(host, port, _oscFloat('/roll', _degrees(data.roll)));
      await _sender.send(host, port, _oscFloat('/pitch', _degrees(data.pitch)));
      await _sender.send(host, port, _oscFloat('/yaw', _degrees(data.yaw)));
      if (mounted) setState(() => _sent += 3);
    } catch (error) {
      if (mounted) setState(() => _error = 'OSC/UDP send failed: $error');
    } finally {
      _sendInProgress = false;
    }
  }

  double _degrees(double radians) => radians * 180 / math.pi;

  Future<void> _stop() async {
    await _motionSubscription?.cancel();
    _motionSubscription = null;
    await _sender.close();
    if (mounted) setState(() => _sending = false);
  }

  @override
  void dispose() {
    _motionSubscription?.cancel();
    _sender.close();
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = _motion;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kadran Motion', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                Text(
                  'DEVICE ORIENTATION',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        letterSpacing: 1.5,
                        color: const Color(0xFFC7F36B),
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Send motion over OSC',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'Roll, pitch and yaw are sent in degrees to your receiver over UDP.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.white70),
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: _hostController,
                  enabled: !_sending,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Receiver IP address',
                    hintText: '192.168.1.100',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.language_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _portController,
                  enabled: !_sending,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'OSC UDP port',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.settings_ethernet_rounded),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(child: _AngleCard(name: 'ROLL', value: motion == null ? null : _degrees(motion.roll))),
                    const SizedBox(width: 10),
                    Expanded(child: _AngleCard(name: 'PITCH', value: motion == null ? null : _degrees(motion.pitch))),
                    const SizedBox(width: 10),
                    Expanded(child: _AngleCard(name: 'YAW', value: motion == null ? null : _degrees(motion.yaw))),
                  ],
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _sending ? _stop : _start,
                  icon: Icon(_sending ? Icons.stop_rounded : Icons.play_arrow_rounded),
                  label: Text(_sending ? 'Stop sending' : 'Start sending'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.circle, size: 9, color: _sending ? const Color(0xFFC7F36B) : Colors.white38),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _sending ? 'Sending 3 OSC messages per motion update' : 'Stopped',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70),
                      ),
                    ),
                    if (_sent > 0)
                      Text('$_sent sent', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white54)),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(_error!, style: const TextStyle(color: Color(0xFFFF8585))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AngleCard extends StatelessWidget {
  const _AngleCard({required this.name, required this.value});

  final String name;
  final double? value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF111719),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          children: [
            Text(name, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white54, letterSpacing: 1.2)),
            const SizedBox(height: 8),
            Text(value == null ? '—' : value!.toStringAsFixed(1), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('deg', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white38)),
          ],
        ),
      );
}

List<int> _oscString(String value) {
  final bytes = <int>[...value.codeUnits, 0];
  while (bytes.length % 4 != 0) {
    bytes.add(0);
  }
  return bytes;
}

Uint8List _oscFloat(String address, double value) {
  final bytes = BytesBuilder(copy: false)
    ..add(_oscString(address))
    ..add(_oscString(',f'));
  final valueBytes = ByteData(4)..setFloat32(0, value, Endian.big);
  bytes.add(valueBytes.buffer.asUint8List());
  return bytes.takeBytes();
}

class OscUdpSender {
  RawDatagramSocket? _socket;
  InternetAddress? _target;
  String? _targetHost;

  Future<void> send(String host, int port, Uint8List packet) async {
    if (_targetHost != host) {
      _socket?.close();
      _socket = null;
      _target = InternetAddress.tryParse(host) ?? (await InternetAddress.lookup(host)).first;
      _targetHost = host;
    }
    final target = _target!;
    _socket ??= await RawDatagramSocket.bind(
      target.type == InternetAddressType.IPv6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4,
      0,
    );
    final sent = _socket!.send(packet, target, port);
    if (sent != packet.length) throw const SocketException('UDP datagram was not sent');
  }

  Future<void> close() async {
    _socket?.close();
    _socket = null;
    _target = null;
    _targetHost = null;
  }
}
