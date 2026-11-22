import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/material.dart';

import 'osc_protocol.dart';
import 'osc_query.dart';

const _background = Color(0xFF0A0E10);
const _surface = Color(0xFF12191B);
const _raised = Color(0xFF1A2325);
const _line = Color(0xFF293436);
const _lime = Color(0xFFC5F36B);
const _muted = Color(0xFF8B999A);

void main() {
  runApp(const KadranApp());
}

class KadranApp extends StatelessWidget {
  const KadranApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Kadran',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: _background,
          colorScheme: ColorScheme.fromSeed(
            seedColor: _lime,
            brightness: Brightness.dark,
            surface: _background,
          ),
          navigationBarTheme: NavigationBarThemeData(
            backgroundColor: _background,
            indicatorColor: const Color(0xFF26321B),
            labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
                  color: states.contains(WidgetState.selected) ? _lime : _muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                )),
          ),
        ),
        home: const KadranHome(),
      );
}

class _Control {
  _Control(this.deviceId, this.deviceName, this.host, this.oscPort, this.parameter, this.value);

  final String deviceId;
  final String deviceName;
  final String host;
  final int oscPort;
  final OscParameter parameter;
  double value;
}

class _Device {
  _Device({required this.id, required this.name, required this.host, required this.httpPort});

  final String id;
  String name;
  final String host;
  final int httpPort;
  int oscPort;
  int webSocketPort = 0;
  bool supportsListen = false;
  bool loading = true;
  String? error;
  List<OscParameter> parameters = [];
}

class KadranHome extends StatefulWidget {
  const KadranHome({super.key});

  @override
  State<KadranHome> createState() => _KadranHomeState();
}

class _KadranHomeState extends State<KadranHome> {
  final _query = OscQueryClient();
  final _devices = <String, _Device>{};
  final _controls = <String, _Control>{};
  final _subscriptions = <StreamSubscription<BonsoirDiscoveryEvent>>[];
  BonsoirDiscovery? _discovery;
  String? _selectedDeviceId;
  String? _selectedSurface;
  int _tab = 0;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _startDiscovery();
  }

  Future<void> _startDiscovery() async {
    try {
      final discovery = BonsoirDiscovery(type: '_oscjson._tcp');
      await discovery.initialize();
      _discovery = discovery;
      final subscription = discovery.eventStream?.listen((event) {
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          event.service.resolve(discovery.serviceResolver);
        } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
          final service = event.service;
          final addresses = service.hostAddresses;
          final host = addresses.isNotEmpty ? addresses.first : service.hostname;
          if (host != null && host.isNotEmpty) {
            unawaited(_addDevice(service.name, host, service.port));
          }
        } else if (event is BonsoirDiscoveryServiceLostEvent) {
          final service = event.service;
          if (mounted) {
            setState(() => _devices.removeWhere((_, device) => device.name == service.name));
          }
        }
      });
      if (subscription != null) _subscriptions.add(subscription);
      await discovery.start();
      if (mounted) setState(() => _scanning = true);
    } catch (error) {
      if (mounted) {
        setState(() => _scanning = false);
        _showMessage('Network discovery could not start: $error');
      }
    }
  }

  Future<void> _addDevice(String name, String host, int httpPort) async {
    final id = '$host:$httpPort';
    if (_devices.containsKey(id)) return;
    final device = _Device(id: id, name: name, host: host, httpPort: httpPort)..oscPort = httpPort;
    if (mounted) setState(() => _devices[id] = device);
    try {
      final info = await _query.loadNamespace(host, httpPort);
      if (!mounted) return;
      setState(() {
        device.name = info.name.isEmpty ? name : info.name;
        device.oscPort = info.oscPort;
        device.webSocketPort = info.webSocketPort;
        device.supportsListen = info.supportsListen;
        device.parameters = info.parameters;
        device.loading = false;
        _selectedDeviceId ??= id;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        device.loading = false;
        device.error = error.toString();
      });
    }
  }

  Future<void> _addManualDevice() async {
    final hostController = TextEditingController();
    final portController = TextEditingController(text: '47802');
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add a device'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: hostController,
              autofocus: true,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'IP address or host'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: portController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'OSCQuery HTTP port'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () {
              final port = int.tryParse(portController.text);
              if (hostController.text.trim().isEmpty || port == null || port < 1 || port > 65535) return;
              Navigator.pop(dialogContext, (hostController.text.trim(), port));
            },
            child: const Text('CONNECT'),
          ),
        ],
      ),
    );
    hostController.dispose();
    portController.dispose();
    if (result != null) {
      await _addDevice(result.$1, result.$1, result.$2);
    }
  }

  void _addControl(_Device device, OscParameter parameter) {
    final key = '${device.id}|${parameter.address}';
    if (_controls.containsKey(key)) return;
    final value = _normalise(parameter, parameter.value);
    setState(() {
      _controls[key] = _Control(
        device.id,
        device.name,
        device.host,
        device.oscPort,
        parameter,
        value,
      );
      _selectedSurface ??= 'Main';
    });
    if (parameter.isReadable) {
      unawaited(_query.readValue(device.host, device.httpPort, parameter.address).then((raw) {
        if (!mounted || raw == null) return;
        final current = _controls[key];
        if (current == null) return;
        setState(() => current.value = _normalise(parameter, raw));
      }).catchError((_) {}));
    }
    setState(() => _tab = 0);
  }

  double _normalise(OscParameter parameter, Object? value) {
    if (parameter.type == 'T' || parameter.type == 'F') {
      return value == true ? 1 : 0;
    }
    if (parameter.type == 's') {
      final index = parameter.choices.indexOf(value?.toString() ?? '');
      return index < 0 ? 0 : index / (parameter.choices.length - 1).clamp(1, 1 << 20);
    }
    final number = value is num ? value.toDouble() : double.tryParse('$value') ?? parameter.minimum;
    return ((number - parameter.minimum) / (parameter.maximum - parameter.minimum))
        .clamp(0.0, 1.0)
        .toDouble();
  }

  Future<void> _send(_Control control, double next) async {
    final parameter = control.parameter;
    setState(() => control.value = next);
    Object? value;
    var type = parameter.type;
    if (type == 'T' || type == 'F') {
      value = next >= 0.5;
      type = value == true ? 'T' : 'F';
    } else if (type == 's') {
      final index = (next * (parameter.choices.length - 1)).round();
      value = parameter.choices[index.clamp(0, parameter.choices.length - 1)];
    } else {
      final raw = parameter.minimum + next * (parameter.maximum - parameter.minimum);
      value = type == 'i' ? raw.round() : raw;
    }

    try {
      final packet = encodeOscMessage(address: parameter.address, type: type, value: value);
      await OscUdp.send(control.host, control.oscPort, packet);
    } catch (error) {
      _showMessage('Could not send OSC: $error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _discovery?.stop();
    _query.close();
    OscUdp.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: _tab == 0 ? _surfacePage() : _devicesPage(),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (value) => setState(() => _tab = value),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'SURFACE'),
            NavigationDestination(icon: Icon(Icons.radar_rounded), label: 'DEVICES'),
          ],
        ),
      );

  Widget _pageHeader(String kicker, String title, {Widget? trailing}) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kicker, style: const TextStyle(color: _lime, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.7)),
                const SizedBox(height: 5),
                Text(title, style: const TextStyle(color: Colors.white, fontSize: 31, fontWeight: FontWeight.w700, letterSpacing: -1.3)),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      );

  Widget _surfacePage() {
    final controls = _controls.values.toList();
    final selectedName = _selectedSurface ?? 'Main';
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth > 600 ? (constraints.maxWidth - 560) / 2 : 22.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _pageHeader('PIXEL STEREO  ·  LIVE CONTROL', 'Kadran',
                  trailing: IconButton.filled(
                    onPressed: () => setState(() => _tab = 1),
                    icon: const Icon(Icons.add_rounded),
                    style: IconButton.styleFrom(backgroundColor: _lime, foregroundColor: _background),
                  )),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(color: _surface, border: Border.all(color: _line), borderRadius: BorderRadius.circular(20)),
                child: Row(
                  children: [
                    const Icon(Icons.wifi_tethering_rounded, color: _lime),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_selectedDeviceId == null ? 'No device selected' : _devices[_selectedDeviceId!]?.name ?? 'Device',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(_selectedDeviceId == null ? 'Discover OSCQuery on your network' : 'OSC ${_devices[_selectedDeviceId!]?.oscPort ?? '—'}',
                              style: const TextStyle(color: _muted, fontSize: 10)),
                        ],
                      ),
                    ),
                    _StatusPill(online: _scanning),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(selectedName.toUpperCase(),
                        style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                  ),
                  Text('${controls.length.toString().padLeft(2, '0')} CONTROLS',
                      style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1)),
                ],
              ),
              const SizedBox(height: 12),
              if (controls.isEmpty)
                Expanded(child: _emptySurface())
              else
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 20),
                    itemCount: controls.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _controlCard(controls[index]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _emptySurface() => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(color: _surface, shape: BoxShape.circle, border: Border.all(color: _line)),
                child: const Icon(Icons.graphic_eq_rounded, size: 34, color: _lime),
              ),
              const SizedBox(height: 24),
              const Text('Your rig.\nAt a touch.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 34, height: 1.04, fontWeight: FontWeight.w700, letterSpacing: -1.4)),
              const SizedBox(height: 10),
              const Text('Connect an OSCQuery device, then add the controls you use most.',
                  textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 13, height: 1.5)),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: () => setState(() => _tab = 1),
                icon: const Icon(Icons.radar_rounded),
                label: const Text('FIND DEVICES'),
                style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: _background),
              ),
            ],
          ),
        ),
      );

  Widget _controlCard(_Control control) {
    final parameter = control.parameter;
    final boolish = parameter.type == 'T' || parameter.type == 'F';
    final choices = parameter.type == 's' ? parameter.choices : const <String>[];
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(color: _surface, border: Border.all(color: _line), borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(parameter.name, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700))),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _controls.remove('${control.deviceId}|${parameter.address}')),
                icon: const Icon(Icons.close_rounded, color: _muted, size: 18),
              ),
            ],
          ),
          Text('${parameter.address}  ·  ${control.deviceName}', style: const TextStyle(color: _muted, fontSize: 9, fontFamily: 'monospace')),
          const SizedBox(height: 13),
          if (boolish)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(control.value >= 0.5 ? 'ON' : 'OFF', style: const TextStyle(color: _lime, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
              value: control.value >= 0.5,
              activeThumbColor: _lime,
              onChanged: (value) => _send(control, value ? 1 : 0),
            )
          else if (choices.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: choices[((control.value * (choices.length - 1)).round()).clamp(0, choices.length - 1)],
              dropdownColor: _raised,
              items: choices.map((choice) => DropdownMenuItem(value: choice, child: Text(choice, overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (value) {
                if (value != null) _send(control, choices.indexOf(value) / (choices.length - 1).clamp(1, 1 << 20));
              },
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text((parameter.minimum + control.value * (parameter.maximum - parameter.minimum)).toStringAsFixed(2),
                        style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w700, letterSpacing: -1)),
                    Text(parameter.type == 'i' ? 'INTEGER' : 'FLOAT',
                        style: const TextStyle(color: _muted, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  ],
                ),
                Slider(
                  value: control.value.clamp(0.0, 1.0),
                  onChanged: (value) => _send(control, value),
                  activeColor: _lime,
                  inactiveColor: _line,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(parameter.minimum.toString(), style: const TextStyle(color: _muted, fontSize: 10)),
                    Text(parameter.maximum.toString(), style: const TextStyle(color: _muted, fontSize: 10)),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _devicesPage() {
    final selected = _selectedDeviceId == null ? null : _devices[_selectedDeviceId!];
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth > 600 ? (constraints.maxWidth - 560) / 2 : 22.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _pageHeader(
                'YOUR LOCAL NETWORK',
                'Devices',
                trailing: IconButton(
                  onPressed: _addManualDevice,
                  icon: const Icon(Icons.add_rounded, color: _lime),
                  tooltip: 'Add by IP address',
                ),
              ),
              const SizedBox(height: 6),
              Text(_scanning ? 'Scanning for OSCQuery devices…' : 'Starting local network discovery…',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 16),
              SizedBox(
                height: selected == null ? 118 : 94,
                child: _devices.isEmpty
                    ? _emptyDeviceCard()
                    : ListView(
                        scrollDirection: Axis.horizontal,
                        children: _devices.values.map((device) {
                          final active = selected?.id == device.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 9),
                            child: InkWell(
                              onTap: () => setState(() => _selectedDeviceId = device.id),
                              borderRadius: BorderRadius.circular(18),
                              child: Container(
                                width: 205,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: active ? const Color(0xFF1B2518) : _surface,
                                  border: Border.all(color: active ? _lime : _line),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(device.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                                    const Spacer(),
                                    Text('${device.host}:${device.httpPort}',
                                        maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: _muted, fontSize: 9, fontFamily: 'monospace')),
                                    const SizedBox(height: 5),
                                    Text(device.loading ? 'READING CONTROLS…' : device.error ?? '${device.parameters.length} PARAMETERS',
                                        maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: _lime, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: .8)),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
              ),
              const SizedBox(height: 16),
              if (selected == null)
                const Expanded(child: SizedBox())
              else
                Expanded(
                  child: selected.error != null
                      ? Center(child: Text(selected.error!, style: const TextStyle(color: Colors.redAccent)))
                      : selected.loading
                          ? const Center(child: CircularProgressIndicator(color: _lime))
                          : selected.parameters.isEmpty
                              ? const Center(child: Text('No writable controls found.', style: TextStyle(color: _muted)))
                              : ListView.separated(
                                  itemCount: selected.parameters.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final parameter = selected.parameters[index];
                                    final key = '${selected.id}|${parameter.address}';
                                    final added = _controls.containsKey(key);
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                                      decoration: BoxDecoration(color: _surface, border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(parameter.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                                const SizedBox(height: 4),
                                                Text(parameter.address, maxLines: 1, overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(color: _muted, fontSize: 9, fontFamily: 'monospace')),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(parameter.type.toUpperCase(),
                                              style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800)),
                                          const SizedBox(width: 8),
                                          IconButton.filled(
                                            visualDensity: VisualDensity.compact,
                                            onPressed: added ? null : () => _addControl(selected, parameter),
                                            icon: Icon(added ? Icons.check_rounded : Icons.add_rounded, size: 17),
                                            style: IconButton.styleFrom(
                                              backgroundColor: added ? _raised : _lime,
                                              foregroundColor: added ? _muted : _background,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _emptyDeviceCard() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(color: _surface, border: Border.all(color: _line), borderRadius: BorderRadius.circular(18)),
        child: const Row(
          children: [
            Icon(Icons.radar_rounded, color: _lime, size: 23),
            SizedBox(width: 12),
            Expanded(
              child: Text('No OSCQuery devices found yet. Make sure your phone and device use the same local network.',
                  style: TextStyle(color: _muted, fontSize: 11, height: 1.45)),
            ),
          ],
        ),
      );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(color: _surface, border: Border.all(color: _line), borderRadius: BorderRadius.circular(30)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 6, color: online ? _lime : _muted),
            const SizedBox(width: 6),
            Text(online ? 'SCANNING' : 'OFFLINE',
                style: TextStyle(color: online ? _lime : _muted, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: .9)),
          ],
        ),
      );
}

class OscUdp {
  static final Map<InternetAddressType, Future<RawDatagramSocket>> _sockets = {};

  static Future<void> send(String host, int port, List<int> packet) async {
    final address = InternetAddress.tryParse(host) ??
        (await InternetAddress.lookup(host)).first;
    final bindAddress = address.type == InternetAddressType.IPv6
        ? InternetAddress.anyIPv6
        : InternetAddress.anyIPv4;
    final socket = await (_sockets[address.type] ??= RawDatagramSocket.bind(bindAddress, 0));
    final sent = socket.send(Uint8List.fromList(packet), address, port);
    if (sent <= 0) throw const SocketException('OSC datagram was not sent');
  }

  static Future<void> close() async {
    for (final socket in _sockets.values) {
      socket.then((value) => value.close());
    }
    _sockets.clear();
  }
}
