// Finds the devices of the network by Bonjour (native on iOS and Android): OSCQuery devices (_oscjson._tcp) are
// listed as they appear; plain OSC services (_osc._udp) are offered to be added.
import 'dart:async';
import 'dart:io';

import 'package:nsd/nsd.dart' as nsd;

class PxsFoundService {
  const PxsFoundService({
    required this.name,
    required this.host,
    required this.port,
    required this.oscQuery,
    this.computer = '',
  });

  final String name; // the instance name on the network
  final String host; // an address when known, else the host name
  final int port;
  final bool oscQuery; // false: plain OSC (UDP)
  final String computer; // the host name, for the dialog

  String get key => '${oscQuery ? 'q' : 'o'}:$name';
}

class PxsDiscovery {
  PxsDiscovery({required this.onFound, required this.onLost});

  final void Function(PxsFoundService s) onFound;
  final void Function(PxsFoundService s) onLost;

  nsd.Discovery? _query, _osc;
  bool _running = false;

  bool get running => _running;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      _query = await nsd.startDiscovery(
        '_oscjson._tcp',
        autoResolve: true,
        ipLookupType: nsd.IpLookupType.v4,
      );
      _query!.addServiceListener((s, status) => _handle(s, status, true));
      for (final s in _query!.services) {
        _handle(s, nsd.ServiceStatus.found, true);
      }
    } on Object {
      // no Bonjour (a simulator without local network access): devices can still be added by hand
    }
    try {
      _osc = await nsd.startDiscovery(
        '_osc._udp',
        autoResolve: true,
        ipLookupType: nsd.IpLookupType.v4,
      );
      _osc!.addServiceListener((s, status) => _handle(s, status, false));
      for (final s in _osc!.services) {
        _handle(s, nsd.ServiceStatus.found, false);
      }
    } on Object {
      // idem
    }
  }

  Future<void> stop() async {
    _running = false;
    final q = _query, o = _osc;
    _query = _osc = null;
    try {
      if (q != null) await nsd.stopDiscovery(q);
      if (o != null) await nsd.stopDiscovery(o);
    } on Object {
      // already gone
    }
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  void _handle(nsd.Service s, nsd.ServiceStatus status, bool oscQuery) {
    final name = s.name;
    final port = s.port;
    if (name == null) return;
    var host = s.host ?? '';
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    final v4 =
        s.addresses
            ?.where((a) => a.type == InternetAddressType.IPv4)
            .toList() ??
        const [];
    final address = v4.isNotEmpty ? v4.first.address : host;
    if (status == nsd.ServiceStatus.lost) {
      onLost(
        PxsFoundService(
          name: name,
          host: address,
          port: port ?? 0,
          oscQuery: oscQuery,
          computer: host,
        ),
      );
      return;
    }
    if (port == null || address.isEmpty) return;
    onFound(
      PxsFoundService(
        name: name,
        host: address,
        port: port,
        oscQuery: oscQuery,
        computer: host,
      ),
    );
  }
}
