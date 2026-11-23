// Small dialogs and sheets the app asks things with.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../state/devices.dart';
import 'theme.dart';

Future<String?> promptText(
  BuildContext context,
  String title, {
  String initial = '',
  String hint = '',
  String action = 'OK',
  String? message,
}) {
  final ctrl = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                message,
                style: K.label(size: 14, color: K.dim, weight: FontWeight.w400),
              ),
            ),
          TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
            onSubmitted: (s) => Navigator.pop(ctx, s.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'OK',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(
        message,
        style: K.label(size: 15, color: K.dim, weight: FontWeight.w400),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action, style: TextStyle(color: danger ? K.bad : K.acc)),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// A choice among a few: returns the index.
Future<int?> choose(
  BuildContext context,
  String title,
  List<(String, String?)> options, {
  String? message,
}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(title, style: K.label(size: 18)),
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                message,
                style: K.label(size: 14, color: K.dim, weight: FontWeight.w400),
              ),
            ),
          for (var i = 0; i < options.length; i++)
            ListTile(
              title: Text(options[i].$1),
              subtitle: options[i].$2 == null ? null : Text(options[i].$2!),
              onTap: () => Navigator.pop(ctx, i),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Adds a device by hand: OSCQuery (its HTTP port) or plain OSC (a UDP port).
Future<void> showAddDevice(BuildContext context, AppState app) async {
  var osc = false;
  final name = TextEditingController(),
      host = TextEditingController(),
      port = TextEditingController(text: '5678');
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final nearby = app.devices.nearby.values.toList();
        return AlertDialog(
          title: const Text('Add a device'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('OSCQuery')),
                    ButtonSegment(value: true, label: Text('OSC')),
                  ],
                  selected: {osc},
                  onSelectionChanged: (s) => set(() {
                    osc = s.first;
                    port.text = osc ? '8000' : '5678';
                  }),
                ),
                const SizedBox(height: 8),
                Text(
                  osc
                      ? 'A plain OSC device has no namespace to read: you give the addresses it takes after.'
                      : 'Devices that announce themselves on the network appear by themselves. Use this for one that does not.',
                  style: K.caption(size: 12.5),
                ),
                const SizedBox(height: 12),
                if (osc && nearby.isNotEmpty) ...[
                  Text('FOUND ON THE NETWORK', style: K.caption(size: 10.5)),
                  const SizedBox(height: 4),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 130),
                    decoration: BoxDecoration(
                      border: Border.all(color: K.line),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final s in nearby)
                          ListTile(
                            dense: true,
                            title: Text(s.name),
                            subtitle: Text('${s.host}:${s.port}'),
                            onTap: () => set(() {
                              name.text = s.name;
                              host.text = s.host;
                              port.text = '${s.port}';
                            }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Name (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: host,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Address or name',
                          hintText: '192.168.1.20',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: port,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: osc ? 'UDP port' : 'HTTP port',
                        ),
                      ),
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      error!,
                      style: K.label(
                        size: 13,
                        color: K.bad,
                        weight: FontWeight.w400,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final h = host.text.trim();
                final p = int.tryParse(port.text.trim()) ?? 0;
                if (h.isEmpty || p < 1 || p > 65535) {
                  set(
                    () => error = 'Give an address and a port from 1 to 65535.',
                  );
                  return;
                }
                final n = name.text.trim().isEmpty
                    ? (osc ? 'OSC $h:$p' : '$h:$p')
                    : name.text.trim();
                if (osc) {
                  app.devices.addOscDevice(n, h, p);
                } else {
                  final id = app.devices.addDevice(n, h, p);
                  app.devices.device(id)
                    ?..online = true
                    ..manual = true;
                  app.devices.open(id);
                }
                Navigator.pop(ctx);
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    ),
  );
}

/// An address a plain OSC device takes.
Future<void> showAddPoint(BuildContext context, AppState app, Device d) async {
  final path = TextEditingController(text: '/');
  final lo = TextEditingController(text: '0'),
      hi = TextEditingController(text: '1');
  var type = 'f';
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        return AlertDialog(
          title: Text('Address of ${d.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: path,
                  autofocus: true,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'OSC address',
                    hintText: '/layer/1/opacity',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in const [
                      ('f', 'Float'),
                      ('i', 'Integer'),
                      ('T', 'On/off'),
                      ('s', 'Text'),
                      ('N', 'Trigger'),
                    ])
                      ChoiceChip(
                        label: Text(t.$2),
                        selected: type == t.$1,
                        onSelected: (_) => set(() => type = t.$1),
                      ),
                  ],
                ),
                if (type == 'f' || type == 'i') ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: lo,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          decoration: const InputDecoration(labelText: 'Min'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: hi,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          decoration: const InputDecoration(labelText: 'Max'),
                        ),
                      ),
                    ],
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      error!,
                      style: K.label(
                        size: 13,
                        color: K.bad,
                        weight: FontWeight.w400,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final ok = app.devices.addPoint(
                  d.id,
                  OscPoint(
                    path: path.text,
                    type: type,
                    min: double.tryParse(lo.text.replaceAll(',', '.')) ?? 0,
                    max: double.tryParse(hi.text.replaceAll(',', '.')) ?? 1,
                  ),
                );
                if (ok) {
                  Navigator.pop(ctx);
                } else {
                  set(
                    () => error =
                        'That address is not valid, or it is already there.',
                  );
                }
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    ),
  );
}
