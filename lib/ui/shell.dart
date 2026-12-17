// The screen: on an iPad the explorer sits beside the page (and the inspector on its other side while editing); on
// an iPhone the page has the screen, with a bar of the main actions under the thumb and the rest in sheets.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/layout.dart';
import '../state/app_state.dart';
import '../state/devices.dart';
import 'canvas.dart';
import 'dialogs.dart';
import 'explorer.dart';
import 'inspector.dart';
import 'desktop.dart';
import 'scope.dart';
import 'paywall.dart';
import 'sheets.dart';
import 'theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  bool _sidebar = true;
  bool? _awake;
  final _scaffold = GlobalKey<ScaffoldState>();
  PersistentBottomSheetController? _sheet;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = AppScope.of(context);
      app.onPaywall = () {
        if (mounted) unawaited(showPaywall(context, app));
      };
    });
    final sheet = kDebugMode ? Platform.environment['OSCQONTROL_SHEET'] : null;
    if (sheet != null) {
      Future<void>.delayed(const Duration(milliseconds: 2500), () {
        if (!mounted) return;
        final app = AppScope.of(context);
        switch (sheet) {
          case 'explorer':
            _openExplorer(context, app, wide: false);
          case 'inspector':
            if (app.selected.isNotEmpty) {
              _inspect(context, app, app.selected.first, wide: false);
            }
          case 'menu':
            showMainMenu(context, app);
          case 'views':
            showViews(context, app);
          case 'prefs':
            showPrefs(context, app);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = AppScope.of(context);
    if (state == AppLifecycleState.resumed) {
      // back from another app: the network may have changed
      unawaited(app.devices.rescan());
      for (final hook in app.resumeHooks) {
        unawaited(hook());
      }
    }
  }

  void _syncAwake(AppState app) {
    if (_awake == app.prefs.keepAwake) return;
    _awake = app.prefs.keepAwake;
    try {
      WakelockPlus.toggle(enable: _awake!);
    } on Object {
      // not available here
    }
  }

  void _openExplorer(BuildContext context, AppState app, {required bool wide}) {
    if (wide) {
      setState(() => _sidebar = !_sidebar);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      builder: (ctx) => AppScope(
        app: app,
        child: Explorer(onDone: () => Navigator.of(ctx).pop(), dense: false),
      ),
    );
  }

  /// On a phone the settings come in a sheet that leaves the tile in view above it (it is not modal: the page stays reachable).
  void _inspect(
    BuildContext context,
    AppState app,
    int id, {
    required bool wide,
  }) {
    app.select(id);
    if (wide || _sheet != null) return;
    final ctl = _scaffold.currentState?.showBottomSheet(
      (ctx) => AppScope(
        app: app,
        child: _InspectorSheet(onClose: () => _sheet?.close()),
      ),
      backgroundColor: const Color(0x00000000),
      enableDrag: false,
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.of(context).size.height,
      ),
    );
    _sheet = ctl;
    ctl?.closed.then((_) {
      if (_sheet == ctl) _sheet = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final phone = box.maxWidth < 600;
        final short = box.maxHeight < 520;
        app.phoneLayout = phone;
        return ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            _syncAwake(app);
            final showInspector =
                wide && app.editing && app.selected.isNotEmpty;
            if (!app.editing && _sheet != null) {
              final s = _sheet;
              _sheet = null;
              WidgetsBinding.instance.addPostFrameCallback((_) => s?.close());
            }
            final scaffold = Scaffold(
              key: _scaffold,
              backgroundColor: K.bg,
              body: Stack(
                children: [
                  SafeArea(
                    top: false,
                    bottom: false,
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            if (wide && _sidebar)
                              Container(
                                width: app.prefs.sidebarWidth,
                                decoration: const BoxDecoration(
                                  color: K.panel,
                                  border: Border(
                                    right: BorderSide(
                                      color: K.line,
                                      width: 0.7,
                                    ),
                                  ),
                                ),
                                child: SafeArea(
                                  right: false,
                                  child: Explorer(draggable: true, dense: true),
                                ),
                              ),
                            // dragged to change the explorer's width (kept between launches)
                            if (wide && _sidebar)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeColumn,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    app.prefs.sidebarWidth =
                                        (app.prefs.sidebarWidth + d.delta.dx)
                                            .clamp(260.0, 560.0);
                                    app.setPrefs(app.prefs);
                                  },
                                  child: const SizedBox(width: 6),
                                ),
                              ),
                            Expanded(
                              child: Column(
                                children: [
                                  _TopBar(
                                    app: app,
                                    wide: wide,
                                    phone: phone,
                                    short: short,
                                    sidebarOpen: _sidebar,
                                    onExplorer: () =>
                                        _openExplorer(context, app, wide: wide),
                                  ),
                                  if (!short) _PageTabs(app: app),
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          child: KeyedSubtree(
                                            key: ValueKey(app.pageId),
                                            child: PageCanvas(
                                              onInspect: (id) => _inspect(
                                                context,
                                                app,
                                                id,
                                                wide: wide,
                                              ),
                                              onAdd: () => _openExplorer(
                                                context,
                                                app,
                                                wide: wide,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: SafeArea(
                                            top: false,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    10,
                                                    0,
                                                    10,
                                                    10,
                                                  ),
                                              child: app.editing
                                                  ? _EditBar(
                                                      app: app,
                                                      wide: wide,
                                                      onExplorer: () =>
                                                          _openExplorer(
                                                            context,
                                                            app,
                                                            wide: wide,
                                                          ),
                                                      onInspect: () {
                                                        if (app
                                                            .selected
                                                            .isNotEmpty) {
                                                          _inspect(
                                                            context,
                                                            app,
                                                            app.selected.first,
                                                            wide: wide,
                                                          );
                                                        }
                                                      },
                                                    )
                                                  : (phone
                                                        ? _PhoneBar(
                                                            app: app,
                                                            onExplorer: () =>
                                                                _openExplorer(
                                                                  context,
                                                                  app,
                                                                  wide: wide,
                                                                ),
                                                          )
                                                        : const SizedBox.shrink()),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        // laid over the page, not beside it: the page keeps its width, so its tiles do not move
                        if (showInspector)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: 360,
                            // a Material, so that the ink of the lists of the inspector shows on the panel
                            child: Material(
                              color: K.panel,
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  border: Border(
                                    left: BorderSide(color: K.line, width: 0.7),
                                  ),
                                ),
                                child: SafeArea(
                                  left: false,
                                  child: InspectorPanel(id: 0),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _Toast(app: app),
                ],
              ),
            );
            return PageShortcuts(
              app: app,
              onSidebar: () => _openExplorer(context, app, wide: wide),
              child: scaffold,
            );
          },
        );
      },
    );
  }
}

class _InspectorSheet extends StatelessWidget {
  const _InspectorSheet({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: true,
      initialChildSize: 0.46,
      minChildSize: 0.16,
      maxChildSize: 0.94,
      snap: true,
      snapSizes: const [0.16, 0.46, 0.94],
      builder: (context, scroll) => DecoratedBox(
        decoration: BoxDecoration(
          color: K.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: K.line, width: 0.8),
          boxShadow: const [
            BoxShadow(color: Color(0x99000000), blurRadius: 30),
          ],
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 5,
              decoration: BoxDecoration(
                color: K.dim2,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: InspectorPanel(id: 0, scroll: scroll, onClose: onClose),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- the top bar

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.app,
    required this.wide,
    required this.phone,
    required this.sidebarOpen,
    required this.onExplorer,
    this.short = false,
  });

  final AppState app;
  final bool wide,
      phone,
      sidebarOpen,
      short; // short: a phone held sideways, where height is precious
  final VoidCallback onExplorer;

  @override
  Widget build(BuildContext context) {
    final ready = app.devices.devices.where((d) => d.ready).length;
    final total = app.devices.devices.length;
    final title = app.store.activeView.isEmpty
        ? 'OSCQontrol'
        : app.store.activeView;
    return Frosted(
      border: false,
      color: K.bg.withValues(alpha: 0.82),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, short ? 2 : 6, 10, short ? 2 : 6),
          child: Row(
            children: [
              if (!phone) ...[
                KButton(
                  icon: wide
                      ? Icons.view_sidebar_rounded
                      : Icons.devices_other_rounded,
                  on: wide && sidebarOpen,
                  tooltip: 'Devices',
                  onTap: onExplorer,
                ),
                const SizedBox(width: 10),
              ],
              if (short)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showViews(context, app),
                    child: Text(title, style: K.label(size: 17), maxLines: 1),
                  ),
                ),
              if (short) Expanded(child: _PageTabs(app: app, inline: true)),
              if (!short)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showViews(context, app),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: K.label(size: 20),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (app.store.views.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(left: 2),
                            child: Icon(
                              Icons.expand_more_rounded,
                              color: K.dim,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onExplorer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: total == 0
                              ? K.dim2
                              : (ready == total
                                    ? K.ok
                                    : (ready > 0 ? K.warn : K.bad)),
                          boxShadow: ready > 0
                              ? K.glow(K.ok, blur: 5, alpha: 0.6)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        total == 0 ? 'No device' : '$ready/$total',
                        style: K.caption(size: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
              if (app.editing) ...[
                KButton(
                  icon: Icons.undo_rounded,
                  onTap: app.store.canUndo ? app.undo : null,
                  tooltip: 'Undo',
                ),
                const SizedBox(width: 6),
                KButton(
                  icon: Icons.redo_rounded,
                  onTap: app.store.canRedo ? app.redo : null,
                  tooltip: 'Redo',
                ),
                const SizedBox(width: 6),
              ],
              if (!phone || app.editing)
                KButton(
                  icon: app.editing ? Icons.check_rounded : Icons.edit_rounded,
                  label: app.editing ? 'Done' : null,
                  on: app.editing,
                  tooltip: 'Edit',
                  onTap: () => app.setEditing(!app.editing),
                ),
              if (!phone) ...[
                const SizedBox(width: 6),
                KButton(
                  icon: Icons.more_horiz_rounded,
                  tooltip: 'Menu',
                  onTap: () => showMainMenu(context, app),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---- the tabs of the pages

class _PageTabs extends StatelessWidget {
  const _PageTabs({required this.app, this.inline = false});

  final AppState app;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final pages = app.pages;
    if (pages.length <= 1 && !app.editing) {
      return SizedBox(height: inline ? 0 : 2);
    }
    return Container(
      height: inline ? 40 : 50,
      decoration: inline
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: K.line, width: 0.5)),
            ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        children: [
          for (final p in pages)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onLongPress: app.editing && p.id != 0
                    ? () => _pageMenu(context, p)
                    : null,
                child: _Chip(
                  label: p.name,
                  on: p.id == app.pageId,
                  onTap: () {
                    K.tick();
                    app.showPage(p.id);
                  },
                ),
              ),
            ),
          if (app.editing)
            _Chip(
              label: '+ Page',
              on: false,
              dashed: true,
              onTap: () async {
                final n = await promptText(context, 'New page', hint: 'Name');
                if (n != null) app.addPage(n);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _pageMenu(BuildContext context, PageRef p) async {
    final i = await choose(context, p.name, [
      ('Rename', null),
      ('Empty the page', null),
      ('Delete the page', null),
    ]);
    if (i == null || !context.mounted) return;
    switch (i) {
      case 0:
        final n = await promptText(context, 'Rename the page', initial: p.name);
        if (n != null && n.isNotEmpty) app.renamePage(p.id, n);
      case 1:
        app.clearPage(p.id);
      case 2:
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
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.on,
    required this.onTap,
    this.dashed = false,
  });

  final String label;
  final bool on, dashed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? K.acc : K.panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? K.acc : K.line),
          boxShadow: on ? K.glow(K.acc, blur: 10, alpha: 0.35) : null,
        ),
        child: Text(
          label,
          style: K.label(size: 14.5, color: on ? K.onAcc : K.text),
        ),
      ),
    );
  }
}

// ---- the bars

class _PhoneBar extends StatelessWidget {
  const _PhoneBar({required this.app, required this.onExplorer});

  final AppState app;
  final VoidCallback onExplorer;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Frosted(
        radius: 30,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KButton(
                icon: Icons.devices_other_rounded,
                label: 'Devices',
                size: 44,
                onTap: onExplorer,
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.edit_rounded,
                label: 'Edit',
                size: 44,
                onTap: () => app.setEditing(true),
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.more_horiz_rounded,
                size: 44,
                tooltip: 'Menu',
                onTap: () => showMainMenu(context, app),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditBar extends StatelessWidget {
  const _EditBar({
    required this.app,
    required this.wide,
    required this.onExplorer,
    required this.onInspect,
  });

  final AppState app;
  final bool wide;
  final VoidCallback onExplorer, onInspect;

  @override
  Widget build(BuildContext context) {
    final sel = app.selected.isNotEmpty;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Frosted(
        radius: 30,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KButton(
                icon: Icons.add_rounded,
                label: 'Add',
                on: true,
                size: 44,
                onTap: onExplorer,
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.view_agenda_outlined,
                tooltip: 'Add a section',
                size: 44,
                onTap: () async {
                  final n = await promptText(
                    context,
                    'New section',
                    hint: 'Title',
                  );
                  if (n != null && n.isNotEmpty) {
                    app.store.checkpoint();
                    app.store.addSection(app.pageId, n);
                    app.store.changed();
                  }
                },
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.library_add_check_outlined,
                tooltip: 'Select several',
                on: app.multiSelect,
                size: 44,
                onTap: () => app.setMultiSelect(!app.multiSelect),
              ),
              Container(
                width: 1,
                height: 26,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: K.line,
              ),
              if (!wide) ...[
                KButton(
                  icon: Icons.tune_rounded,
                  tooltip: 'Settings',
                  size: 44,
                  onTap: sel ? onInspect : null,
                ),
                const SizedBox(width: 8),
              ],
              KButton(
                icon: Icons.copy_all_rounded,
                tooltip: 'Duplicate',
                size: 44,
                onTap: sel ? app.duplicateSelected : null,
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.content_copy_rounded,
                tooltip: 'Copy',
                size: 44,
                onTap: sel ? () => app.copySelected() : null,
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.content_paste_rounded,
                tooltip: 'Paste',
                size: 44,
                onTap: app.clipboard.isEmpty ? null : app.paste,
              ),
              const SizedBox(width: 8),
              KButton(
                icon: Icons.delete_outline_rounded,
                tooltip: 'Delete',
                danger: true,
                size: 44,
                onTap: sel ? app.removeSelected : null,
              ),
              Container(
                width: 1,
                height: 26,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: K.line,
              ),
              KButton(
                icon: Icons.more_horiz_rounded,
                size: 44,
                tooltip: 'Menu',
                onTap: () => showMainMenu(context, app),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- a word for a moment

class _Toast extends StatefulWidget {
  const _Toast({required this.app});

  final AppState app;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> {
  int _seen = 0;
  String _text = '';
  Timer? _hide;
  bool _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Toast old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final app = widget.app;
    if (app.noticeSerial == _seen) return;
    _seen = app.noticeSerial;
    _text = app.notice;
    _shown = true;
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        if (widget.app.noticeSerial != _seen) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(_sync);
          });
        }
        return Positioned(
          left: 24,
          right: 24,
          top: MediaQuery.of(context).padding.top + 64,
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: _shown ? 1 : 0,
              child: Center(
                child: Frosted(
                  radius: 20,
                  color: K.panel2.withValues(alpha: 0.92),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    child: Text(
                      _text,
                      textAlign: TextAlign.center,
                      style: K.label(size: 14.5),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The count of the devices, for the tests.
int readyDevices(AppState app) =>
    app.devices.devices.where((d) => d.state == DeviceState.ready).length;

/// How many controls a page holds, for the tests.
int controlsOnPage(AppState app, int page) =>
    pageItems(app.store.controls, page).length;
