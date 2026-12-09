// The sheets of the app: the menu, views, pages, preferences, about, and opening and sharing an interface.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/control.dart';
import '../core/json.dart';
import '../core/layout.dart';
import '../net/web_server.dart' show WebServer;
import '../state/app_state.dart';
import 'dialogs.dart';
import 'paywall.dart';
import 'theme.dart';

const kVersion = '1.0.0';

Future<T?> _sheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool full = false,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: BoxConstraints(
    maxWidth: 640,
    maxHeight: MediaQuery.of(context).size.height * (full ? 0.92 : 0.8),
  ),
  builder: builder,
);

Widget _title(String text, {Widget? trailing}) => Padding(
  padding: const EdgeInsets.fromLTRB(20, 0, 14, 8),
  child: Row(
    children: [
      Expanded(child: Text(text, style: K.label(size: 22))),
      ?trailing,
    ],
  ),
);

// ---- the menu

Future<void> showMainMenu(BuildContext context, AppState app) async {
  final entries = <(IconData, String, String?, Future<void> Function())>[
    (
      Icons.layers_rounded,
      'Views',
      'Whole layouts kept under a name',
      () => showViews(context, app),
    ),
    (
      Icons.view_carousel_rounded,
      'Pages',
      'Add, rename, order',
      () => showPages(context, app),
    ),
    (
      Icons.note_add_outlined,
      'New interface',
      'Start again with an empty page',
      () => _newInterface(context, app),
    ),
    (
      Icons.folder_open_rounded,
      'Open…',
      'A .oscqontrol file',
      () => openInterface(context, app),
    ),
    (
      Icons.ios_share_rounded,
      'Share or save…',
      'Send this interface as a .oscqontrol file',
      () => shareInterface(context, app),
    ),
    if (app.editing)
      (
        Icons.select_all_rounded,
        'Select all',
        'Every tile of this page',
        () async => app.selectAll(),
      ),
    (
      Icons.tune_rounded,
      'Preferences',
      'Default widgets, haptics, screen',
      () => showPrefs(context, app),
    ),
    (
      Icons.info_outline_rounded,
      'About OSCQontrol',
      null,
      () => showAbout(context, app),
    ),
  ];
  final i = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var k = 0; k < entries.length; k++)
            ListTile(
              leading: Icon(entries[k].$1, color: K.acc),
              title: Text(entries[k].$2),
              subtitle: entries[k].$3 == null
                  ? null
                  : Text(entries[k].$3 ?? ''),
              onTap: () => Navigator.pop(ctx, k),
            ),
          const SizedBox(height: 6),
        ],
      ),
    ),
  );
  if (i != null && context.mounted) await entries[i].$4();
}

Future<void> _newInterface(BuildContext context, AppState app) async {
  if (await confirm(
    context,
    'New interface',
    'The page, its views and their controls are replaced by an empty page. You can undo it.',
    action: 'Start again',
    danger: true,
  )) {
    app.newInterface();
  }
}

// ---- views

Future<void> showViews(BuildContext context, AppState app) {
  return _sheet<void>(context, (ctx) => _ViewsSheet(app: app));
}

class _ViewsSheet extends StatelessWidget {
  const _ViewsSheet({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final names = app.store.viewNames;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(
                'Views',
                trailing: KButton(
                  icon: Icons.add_rounded,
                  label: 'New view',
                  size: 38,
                  on: true,
                  onTap: () async {
                    final n = await promptText(
                      context,
                      'New view',
                      hint: 'Name',
                      message:
                          'Keeps this layout as it is, with all its pages.',
                    );
                    if (n != null) app.store.newView(n);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'A view is a whole layout. Tap one to show it; what you change on the page changes in the active view.',
                  style: K.label(
                    size: 13.5,
                    color: K.dim,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
              if (names.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No view yet.',
                    style: K.label(
                      size: 15,
                      color: K.dim,
                      weight: FontWeight.w400,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final n in names)
                        ListTile(
                          leading: Icon(
                            n == app.store.activeView
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: n == app.store.activeView ? K.acc : K.dim,
                          ),
                          title: Text(n),
                          onTap: () {
                            app.store.recallView(n);
                            Navigator.pop(context);
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 20,
                                  color: K.dim,
                                ),
                                onPressed: () async {
                                  final to = await promptText(
                                    context,
                                    'Rename the view',
                                    initial: n,
                                  );
                                  if (to != null &&
                                      !app.store.renameView(n, to)) {
                                    app.say('That name is not possible');
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: K.dim,
                                ),
                                onPressed: () async {
                                  if (await confirm(
                                    context,
                                    'Delete $n?',
                                    'The view is deleted. The page stays as it is.',
                                    action: 'Delete',
                                    danger: true,
                                  )) {
                                    app.store.deleteView(n);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---- pages

Future<void> showPages(BuildContext context, AppState app) =>
    _sheet<void>(context, (ctx) => _PagesSheet(app: app));

class _PagesSheet extends StatelessWidget {
  const _PagesSheet({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final pages = app.pages;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(
                'Pages',
                trailing: KButton(
                  icon: Icons.add_rounded,
                  label: 'New page',
                  size: 38,
                  on: true,
                  onTap: () async {
                    final n = await promptText(
                      context,
                      'New page',
                      hint: 'Name',
                    );
                    if (n != null) app.addPage(n);
                  },
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in pages)
                      ListTile(
                        leading: Icon(
                          p.id == app.pageId
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: p.id == app.pageId ? K.acc : K.dim,
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          '${pageItems(app.store.controls, p.id).length} controls',
                        ),
                        onTap: () {
                          app.showPage(p.id);
                          Navigator.pop(context);
                        },
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_horiz_rounded,
                            color: K.dim,
                          ),
                          color: K.panel2,
                          onSelected: (v) async {
                            switch (v) {
                              case 'rename':
                                final n = await promptText(
                                  context,
                                  'Rename the page',
                                  initial: p.name,
                                );
                                if (n != null && n.isNotEmpty && p.id != 0) {
                                  app.renamePage(p.id, n);
                                }
                              case 'up':
                                app.store.checkpoint();
                                app.store.movePage(p.id, -1);
                                app.store.changed();
                              case 'down':
                                app.store.checkpoint();
                                app.store.movePage(p.id, 1);
                                app.store.changed();
                              case 'clear':
                                if (await confirm(
                                  context,
                                  'Empty ${p.name}?',
                                  'Its controls are removed (you can undo).',
                                  action: 'Empty',
                                  danger: true,
                                )) {
                                  app.clearPage(p.id);
                                }
                              case 'delete':
                                if (await confirm(
                                  context,
                                  'Delete ${p.name}?',
                                  'The page and its controls are removed (you can undo).',
                                  action: 'Delete',
                                  danger: true,
                                )) {
                                  app.removePage(p.id);
                                }
                            }
                          },
                          itemBuilder: (_) => [
                            if (p.id != 0)
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename'),
                              ),
                            if (p.id != 0)
                              const PopupMenuItem(
                                value: 'up',
                                child: Text('Move before'),
                              ),
                            if (p.id != 0)
                              const PopupMenuItem(
                                value: 'down',
                                child: Text('Move after'),
                              ),
                            const PopupMenuItem(
                              value: 'clear',
                              child: Text('Empty'),
                            ),
                            if (p.id != 0)
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---- preferences

Future<void> showPrefs(BuildContext context, AppState app) =>
    _sheet<void>(context, (ctx) => _PrefsSheet(app: app), full: true);

class _PrefsSheet extends StatefulWidget {
  const _PrefsSheet({required this.app});

  final AppState app;

  @override
  State<_PrefsSheet> createState() => _PrefsSheetState();
}

class _PrefsSheetState extends State<_PrefsSheet> {
  Prefs get p => widget.app.prefs;

  void _save() {
    widget.app.setPrefs(p);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    const names = {
      'float': 'Decimal numbers',
      'int': 'Whole numbers',
      'bool': 'Switches',
      'choice': 'Choices',
      'trigger': 'Triggers',
      'text': 'Text',
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _title('Preferences'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Text(
            'THE WIDGET OF A NEW CONTROL',
            style: K.caption(size: 11),
          ),
        ),
        for (final e in Prefs.typeWidgets.entries)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(names[e.key]!, style: K.label(size: 15)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final w in e.value)
                      ChoiceChip(
                        label: Text(Control.widgetNames[w] ?? w),
                        selected: p.widgets[e.key] == w,
                        onSelected: (_) {
                          p.widgets[e.key] = w;
                          _save();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        const Divider(height: 28),
        SwitchListTile(
          title: const Text('Keep the screen awake'),
          subtitle: const Text('While OSCQontrol is open'),
          value: p.keepAwake,
          onChanged: (v) {
            p.keepAwake = v;
            _save();
          },
        ),
        SwitchListTile(
          title: const Text('Fit the page to the screen'),
          subtitle: const Text(
            'No scrolling: the rows share the height (when you are not editing)',
          ),
          value: p.fitPage,
          onChanged: (v) {
            p.fitPage = v;
            _save();
          },
        ),
        SwitchListTile(
          title: const Text('Be an OSCQuery device'),
          subtitle: Text(
            widget.app.selfHttp == 0
                ? 'Other software can find OSCQontrol and drive its pages and controls'
                : widget.app.selfAnnounceError.isNotEmpty
                ? 'Not announced on the network: ${widget.app.selfAnnounceError}. Allow OSCQontrol to use the local network in Settings.'
                : '${widget.app.selfName} · UDP ${widget.app.selfOsc} · HTTP ${widget.app.selfHttp}',
          ),
          value: p.deviceOn,
          onChanged: (v) {
            p.deviceOn = v;
            _save();
          },
        ),
        if (widget.app.webStatus.isNotEmpty) ...[
          SwitchListTile(
            title: const Text('Web page on the network'),
            subtitle: Text(widget.app.webStatus),
            value: p.webOn,
            onChanged: (v) {
              p.webOn = v;
              _save();
            },
          ),
          if (p.webOn)
            for (final url in widget.app.webUrls)
              ListTile(
                dense: true,
                leading: const Icon(Icons.language, size: 20),
                title: SelectableText(url, style: K.mono),
                trailing: const Icon(Icons.copy, size: 18),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copied $url')),
                    );
                  }
                },
              ),
          if (p.webOn)
            ListTile(
              title: const Text('Web page code'),
              subtitle: Text(
                p.webPin.isEmpty
                    ? 'None: anyone on the network can open the page'
                    : 'Asked before the page opens',
              ),
              onTap: () async {
                final v = await promptText(
                  context,
                  'Web page code',
                  initial: p.webPin,
                  hint: '4 to 32 letters or digits, empty for none',
                );
                if (v == null) return;
                if (v.isNotEmpty && !WebServer.pinValid(v)) return;
                p.webPin = v;
                _save();
              },
            ),
        ],
        SwitchListTile(
          title: const Text('Haptic feedback'),
          subtitle: const Text(
            'A tick at the ends of a fader, a tap on a button',
          ),
          value: p.haptics,
          onChanged: (v) {
            p.haptics = v;
            _save();
          },
        ),
      ],
    );
  }
}

// ---- about

Future<void> showAbout(BuildContext context, AppState app) => _sheet<void>(
  context,
  (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2A2A31), Color(0xFF16161A)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: K.line),
            boxShadow: K.glow(K.acc, blur: 24, alpha: 0.25),
          ),
          child: const Center(
            child: Icon(Icons.speed_rounded, color: K.acc, size: 44),
          ),
        ),
        const SizedBox(height: 16),
        Text('OSCQontrol', style: K.label(size: 28)),
        Text('Version $kVersion', style: K.caption(size: 13)),
        const SizedBox(height: 14),
        Text(
          'Explore the OSCQuery devices of your network and play them on a page of touch controls. A Pixel Stereo application, the same as the desktop application, for iPhone and iPad.',
          textAlign: TextAlign.center,
          style: K.label(size: 15, color: K.dim, weight: FontWeight.w400),
        ),
        const SizedBox(height: 12),
        Text(
          '© 2026 Pixel Stereo. All rights reserved.',
          style: K.caption(size: 12),
        ),
        if (app.pro?.bySerial ?? false) ...[
          const SizedBox(height: 14),
          if (app.pro!.licence case final licence?)
            Text('Licensed to ${licence.holder}', style: K.label(size: 14))
          else
            KButton(
              label: 'Enter a serial number',
              size: 42,
              onTap: () {
                Navigator.of(ctx).pop();
                showPaywall(context, app);
              },
            ),
        ],
      ],
    ),
  ),
);

// ---- files

Future<void> openInterface(BuildContext context, AppState app) async {
  try {
    final f = await FilePicker.pickFile(
      dialogTitle: 'Open a OSCQontrol interface',
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final o = mapOf(jsonDecode(utf8.decode(bytes)));
    app.store.checkpoint();
    final err = app.loadDocument(o);
    app.say(err ?? 'Opened ${f.name}');
  } on Object catch (e) {
    app.say('That file cannot be opened ($e)');
  }
}

/// Opens a document that arrived as text (from a file the system handed over).
String? openText(AppState app, String text) {
  try {
    app.store.checkpoint();
    return app.loadDocument(mapOf(jsonDecode(text)));
  } on Object catch (e) {
    return 'That file cannot be opened ($e)';
  }
}

Future<void> shareInterface(BuildContext context, AppState app) async {
  try {
    final dir = await getTemporaryDirectory();
    final names = app.store.activeView.isEmpty
        ? 'Interface'
        : app.store.activeView.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_');
    final file = File('${dir.path}/$names.oscqontrol');
    await file.writeAsString(app.exportText());
    if (!context.mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'OSCQontrol interface',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } on Object catch (e) {
    app.say('Cannot share ($e)');
  }
}
