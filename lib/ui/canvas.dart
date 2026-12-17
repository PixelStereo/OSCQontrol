// The page: tiles on a grid of 12 columns. Played with the fingers; in edit mode a tile is selected by a tap, moved by
// a long press (or by a drag once selected) and resized by its corner, and the others make room. With a mouse: a drag moves
// at once, Cmd/Ctrl or Shift adds to the selection, a rectangle drawn on the background selects, and Alt held plays a tile.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/control.dart';
import '../core/json.dart';
import '../core/layout.dart';
import '../state/app_state.dart';
import 'desktop.dart';
import 'dialogs.dart';
import 'explorer.dart' show DropPayload;
import 'scope.dart';
import 'theme.dart';
import 'tile.dart';
import 'touch.dart';

class PageCanvas extends StatefulWidget {
  const PageCanvas({super.key, required this.onInspect, this.onAdd});

  final void Function(int id) onInspect;
  final VoidCallback? onAdd;

  @override
  State<PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<PageCanvas> {
  final _scroll = ScrollController();

  // a move in progress
  Set<int> _moving = {};
  Map<int, Placed> _origin = {};
  Offset _delta = Offset.zero;
  Offset _startGlobal = Offset.zero;
  double _startScroll = 0;
  List<Placed>? _preview;

  // a resize in progress
  int _resizing = 0;
  Offset _resizeStart = Offset.zero;
  Placed? _resizeOrigin;

  double _cell = 30, _rowH = 46;

  // the rectangle being drawn to select, in the page's own coordinates, and what was selected before it
  Rect? _band;
  Set<int> _bandBase = {};
  bool _alt = false;

  bool _keys(KeyEvent _) {
    if (_alt != altHeld && mounted) setState(() => _alt = altHeld);
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_keys);
  }

  void _updateBand(AppState app, List<Placed> items, Offset to) {
    final r = Rect.fromPoints(_band!.topLeft, to);
    setState(
      () => _band = Rect.fromLTRB(_band!.left, _band!.top, to.dx, to.dy),
    );
    app.selectOnly({
      ..._bandBase,
      for (final p in items)
        if (!p.c.isGroup &&
            r.overlaps(
              Rect.fromLTWH(p.x * _cell, p.y * _rowH, p.w * _cell, p.h * _rowH),
            ))
          p.c.id,
    });
  }

  // the page scrolls by itself while a tile is dragged near its top or bottom edge
  Timer? _autoScroll;
  Offset _lastGlobal = Offset.zero;
  List<Placed> _dragBase = const [];

  void _startAutoScroll(AppState app, List<Placed> items) {
    _dragBase = items;
    _autoScroll?.cancel();
    _autoScroll = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_moving.isEmpty || !_scroll.hasClients || !mounted) return;
      final box = context.findRenderObject() as RenderBox;
      final top = box.localToGlobal(Offset.zero).dy,
          bottom = top + box.size.height;
      var dir = 0.0;
      if (_lastGlobal.dy < top + 70) {
        dir = -1;
      } else if (_lastGlobal.dy > bottom - 110) {
        dir = 1;
      }
      if (dir == 0) return;
      final next = clampD(
        _scroll.offset + dir * 9,
        0,
        _scroll.position.maxScrollExtent,
      );
      if (next == _scroll.offset) return;
      _scroll.jumpTo(next);
      _updateMove(app, _dragBase, _lastGlobal);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keys);
    _autoScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<Placed> _items(AppState app) =>
      layoutOf(pageItems(app.store.controls, app.pageId), app.store.sizeOf);

  // ---- move

  void _beginMove(AppState app, int id, List<Placed> items, Offset global) {
    if (!app.selected.contains(id)) {
      app.select(id, additive: app.multiSelect || commandHeld || shiftHeld);
    }
    final ids = <int>{
      ...(app.selected.contains(id) ? app.selected : {id}),
    };
    // a section moves with what it holds
    final all = app.store.withChildren(ids);
    _moving = {
      for (final i in items)
        if (all.contains(i.c.id)) i.c.id,
    };
    _origin = {
      for (final i in items)
        if (_moving.contains(i.c.id)) i.c.id: Placed(i.c, i.x, i.y, i.w, i.h),
    };
    _startGlobal = global;
    _startScroll = _scroll.hasClients ? _scroll.offset : 0;
    _delta = Offset.zero;
    K.bump();
    _lastGlobal = global;
    _startAutoScroll(app, items);
    setState(() => _preview = items);
  }

  void _updateMove(AppState app, List<Placed> items, Offset global) {
    if (_moving.isEmpty) return;
    _lastGlobal = global;
    final scrolled = (_scroll.hasClients ? _scroll.offset : 0) - _startScroll;
    _delta = global - _startGlobal + Offset(0, scrolled);
    final dx = (_delta.dx / _cell).round(), dy = (_delta.dy / _rowH).round();
    final copies = [for (final i in items) Placed(i.c, i.x, i.y, i.w, i.h)];
    final fixed = <Placed>[];
    for (final p in copies) {
      final o = _origin[p.c.id];
      if (o == null) continue;
      p
        ..x = (o.x + dx).clamp(0, Control.gridColumns - p.w)
        ..y = math.max(0, o.y + dy);
      fixed.add(p);
    }
    resolveLayout(copies, fixed);
    setState(() => _preview = copies);
  }

  void _endMove(AppState app) {
    _autoScroll?.cancel();
    _autoScroll = null;
    final prev = _preview;
    if (prev != null && _moving.isNotEmpty) {
      var changed = false;
      for (final p in prev) {
        final o = _origin[p.c.id];
        if (o != null && (o.x != p.x || o.y != p.y)) changed = true;
      }
      if (!changed) {
        for (final p in prev) {
          if (p.c.gw > 0 && (p.c.gx != p.x || p.c.gy != p.y)) changed = true;
        }
      }
      if (changed) {
        app.store.checkpoint();
        app.setLayouts({for (final p in prev) p.c.id: (p.x, p.y, p.w, p.h)});
      }
    }
    setState(() {
      _moving = {};
      _origin = {};
      _preview = null;
      _delta = Offset.zero;
    });
  }

  // ---- resize

  void _beginResize(
    AppState app,
    Placed it,
    List<Placed> items,
    Offset global,
  ) {
    _resizing = it.c.id;
    _resizeStart = global;
    _resizeOrigin = Placed(it.c, it.x, it.y, it.w, it.h);
    K.bump();
    setState(() => _preview = items);
  }

  void _updateResize(AppState app, List<Placed> items, Offset global) {
    final o = _resizeOrigin;
    if (o == null) return;
    final d = global - _resizeStart;
    final (minW, minH) = o.c.minSize;
    final w = (o.w + (d.dx / _cell).round()).clamp(
      minW,
      Control.gridColumns - o.x,
    );
    final h = math.max(minH, o.h + (d.dy / _rowH).round());
    final copies = [for (final i in items) Placed(i.c, i.x, i.y, i.w, i.h)];
    final me = copies.firstWhere((p) => p.c.id == _resizing);
    me
      ..w = w
      ..h = h;
    resolveLayout(copies, [me]);
    setState(() => _preview = copies);
  }

  void _endResize(AppState app) {
    final prev = _preview;
    final o = _resizeOrigin;
    if (prev != null && o != null) {
      final me = prev.firstWhere((p) => p.c.id == _resizing);
      if (me.w != o.w || me.h != o.h) {
        app.store.checkpoint();
        app.setLayouts({for (final p in prev) p.c.id: (p.x, p.y, p.w, p.h)});
        if (me.c.kind == ControlKind.group) K.tick();
      }
    }
    setState(() {
      _resizing = 0;
      _resizeOrigin = null;
      _preview = null;
    });
  }

  // ---- something dropped from the explorer

  Future<void> _drop(AppState app, DropPayload p, Offset global) async {
    final box = context.findRenderObject() as RenderBox;
    final local = box.globalToLocal(global);
    final scrollY = _scroll.hasClients ? _scroll.offset : 0.0;
    final x = ((local.dx - 6) / _cell).floor().clamp(
      0,
      Control.gridColumns - 1,
    );
    final y = math.max(0, ((local.dy + scrollY) / _rowH).floor());
    final alt = altHeld;
    if (p.node) {
      var asPage = alt;
      if (!alt && isComputer) {
        final c = await choose(context, 'Add all of it', [
          ('In a section of this page', 'A title, then the controls'),
          ('In a page of their own', 'A new page named after it'),
        ]);
        if (c == null || !mounted) return;
        asPage = c == 1;
      }
      final n = app.addNode(p.scope, p.path, asPage: asPage);
      if (n == 0 && !app.store.canAdd(1)) return; // the paywall is open
      app.say(n == 0 ? 'Nothing to add there' : 'Added $n controls');
      return;
    }
    final targets = [(p.scope, p.path), ...p.others];
    Placed? over;
    for (final it in _items(app)) {
      if (!it.c.isGroup &&
          x >= it.x &&
          x < it.x + it.w &&
          y >= it.y &&
          y < it.y + it.h) {
        over = it;
      }
    }
    if (over != null) {
      // Alt: the tile sends to this one as well, so it becomes a multi-target interaction
      if (!over.c.macro && alt && !app.toMulti(over.c.id)) {
        app.say('This one cannot send to several');
      } else if (over.c.macro) {
        final n = app.addToMacro(over.c.id, targets);
        app.say(n == 0 ? 'Not possible there' : 'Added to ${over.c.name}');
      } else {
        app.say(app.retarget(over.c.id, p.scope, p.path));
      }
      return;
    }
    if (targets.length > 1) {
      // two numbers of one device make an XY pad
      if (targets.length == 2 &&
          targets[0].$1 == targets[1].$1 &&
          app.addPad(p.scope, targets[0].$2, targets[1].$2, at: (x, y)) != 0) {
        K.bump();
        return;
      }
      if (!app.room(targets.length)) return;
      var n = 0;
      for (final (scope, path) in targets) {
        if (app.addParam(scope, path) != 0) n++;
      }
      app.say('Added $n controls');
      return;
    }
    final id = app.addParam(p.scope, p.path, at: (x, y));
    if (id == 0) {
      app.say('Nothing on the page can show this one');
    } else {
      K.bump();
    }
  }

  // ---- drawing

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final base = _items(app);
        final shown = _preview ?? base;
        final editing = app.editing;
        return LayoutBuilder(
          builder: (context, box) {
            const hpad = 6.0;
            final w = box.maxWidth - 2 * hpad;
            _cell = w / Control.gridColumns;
            _rowH = _cell < 40 ? 64 : clampD(_cell, 46, 84);
            final rows = rowsOf(shown);
            // fit only squeezes a page that is too tall. It is worked out from the stored page, not the one being
            // edited, so the tiles keep their size when edit mode starts or a tile grows
            if (app.prefs.fitPage && base.isNotEmpty) {
              _rowH = math.min(
                _rowH,
                clampD((box.maxHeight - 16) / rowsOf(base), 28, 200),
              );
            }
            final fit = app.prefs.fitPage && !editing && base.isNotEmpty;
            final contentH = fit
                ? box.maxHeight
                : math.max(
                    box.maxHeight,
                    (rows + (editing ? 3 : 1)) * _rowH + 100,
                  );
            final children = <Widget>[];
            if (editing) {
              children.add(
                Positioned.fill(
                  child: CustomPaint(painter: _GridDots(_cell, _rowH)),
                ),
              );
            }
            // a mouse draws a rectangle on the background (a finger scrolls there)
            if (editing) {
              children.add(
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    supportedDevices: const {PointerDeviceKind.mouse},
                    dragStartBehavior: DragStartBehavior.down,
                    onTap: app.clearSelection,
                    onPanStart: (d) {
                      _bandBase = commandHeld || shiftHeld
                          ? {...app.selected}
                          : {};
                      setState(
                        () => _band = Rect.fromPoints(
                          d.localPosition,
                          d.localPosition,
                        ),
                      );
                    },
                    onPanUpdate: (d) => _updateBand(app, base, d.localPosition),
                    onPanEnd: (_) => setState(() => _band = null),
                    onPanCancel: () => setState(() => _band = null),
                  ),
                ),
              );
            }
            final dragged = <Widget>[];
            for (final p in shown) {
              final c = p.c;
              final selected = app.selected.contains(c.id);
              final isMoving = _moving.contains(c.id);
              final rect = Rect.fromLTWH(
                p.x * _cell,
                p.y * _rowH,
                p.w * _cell,
                p.h * _rowH,
              );
              Rect at = rect;
              if (isMoving) {
                // the ghost where it will land; the tile itself follows the finger (and stays the same widget, so that its gesture goes on)
                children.add(
                  Positioned.fromRect(
                    rect: rect.deflate(5),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: K.acc.withValues(alpha: 0.6),
                          width: 1.5,
                        ),
                        color: K.acc.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                );
                final o = _origin[c.id]!;
                at = Rect.fromLTWH(
                  o.x * _cell + _delta.dx,
                  o.y * _rowH + _delta.dy,
                  o.w * _cell,
                  o.h * _rowH,
                );
              }
              Widget tile = ControlTile(
                control: c,
                editing: editing,
                selected: selected || isMoving,
                dragging: isMoving,
              );
              if (editing && !_alt) {
                tile = _EditGestures(
                  selected: selected || isComputer,
                  onTap: () {
                    if (commandHeld || shiftHeld) {
                      app.select(c.id, additive: true);
                    } else if (selected &&
                        app.selected.length == 1 &&
                        !app.multiSelect) {
                      widget.onInspect(c.id);
                    } else {
                      app.select(c.id, additive: app.multiSelect);
                    }
                    K.tick();
                  },
                  onMoveStart: (g) => _beginMove(app, c.id, base, g),
                  onMoveUpdate: (g) => _updateMove(app, base, g),
                  onMoveEnd: () => _endMove(app),
                  child: tile,
                );
              }
              final isResizing = _resizing == c.id;
              final positioned = AnimatedPositioned(
                key: ValueKey(c.id),
                duration: _preview == null || isMoving
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                left: at.left,
                top: at.top,
                width: at.width,
                height: at.height,
                child: tile,
              );
              (isMoving ? dragged : children).add(positioned);
              if (editing &&
                      selected &&
                      app.selected.length == 1 &&
                      !isResizing ||
                  (editing && isResizing)) {
                children.add(
                  Positioned(
                    left: rect.right - 40,
                    top: rect.bottom - 40,
                    width: 40,
                    height: 40,
                    child: GlobalDrag(
                      onStart: (g) => _beginResize(app, p, base, g),
                      onUpdate: (g) => _updateResize(app, base, g),
                      onEnd: (g) => _endResize(app),
                      child: Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: K.acc,
                            shape: BoxShape.circle,
                            boxShadow: K.glow(K.acc, blur: 8, alpha: 0.5),
                          ),
                          child: const Icon(
                            Icons.open_in_full_rounded,
                            size: 13,
                            color: K.onAcc,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }
            }
            children.addAll(dragged);
            if (_band case final band?) {
              children.add(
                Positioned.fromRect(
                  rect: Rect.fromPoints(band.topLeft, band.bottomRight),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: K.acc),
                        color: K.acc.withValues(alpha: 0.1),
                      ),
                    ),
                  ),
                ),
              );
            }
            final empty = base.isEmpty;
            return DragTarget<DropPayload>(
              onWillAcceptWithDetails: (_) => true,
              onAcceptWithDetails: (d) => _drop(app, d.data, d.offset),
              builder: (context, candidates, _) => Stack(
                children: [
                  Scrollbar(
                    controller: _scroll,
                    thickness: 4,
                    radius: const Radius.circular(2),
                    child: SingleChildScrollView(
                      controller: _scroll,
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: hpad),
                      child: SizedBox(
                        height: contentH,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: children,
                        ),
                      ),
                    ),
                  ),
                  if (empty)
                    Positioned.fill(
                      child: _EmptyPage(editing: editing, onAdd: widget.onAdd),
                    ),
                  if (candidates.isNotEmpty)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: K.acc.withValues(alpha: 0.7),
                              width: 2,
                            ),
                            color: K.acc.withValues(alpha: 0.05),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _EditGestures extends StatelessWidget {
  const _EditGestures({
    required this.child,
    required this.selected,
    required this.onTap,
    required this.onMoveStart,
    required this.onMoveUpdate,
    required this.onMoveEnd,
  });

  final Widget child;
  final bool selected;
  final VoidCallback onTap;
  final void Function(Offset global) onMoveStart, onMoveUpdate;
  final VoidCallback onMoveEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // two fingers on a trackpad scroll the page: they are not a drag of the tile
      supportedDevices: isComputer
          ? const {
              PointerDeviceKind.mouse,
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
            }
          : null,
      onTap: onTap,
      onLongPressStart: (d) => onMoveStart(d.globalPosition),
      onLongPressMoveUpdate: (d) => onMoveUpdate(d.globalPosition),
      onLongPressEnd: (d) => onMoveEnd(),
      onLongPressCancel: () {},
      // once selected, a drag moves it at once
      onPanStart: selected ? (d) => onMoveStart(d.globalPosition) : null,
      onPanUpdate: selected ? (d) => onMoveUpdate(d.globalPosition) : null,
      onPanEnd: selected ? (d) => onMoveEnd() : null,
      onPanCancel: selected ? onMoveEnd : null,
      dragStartBehavior: DragStartBehavior.down,
      child: AbsorbPointer(child: child),
    );
  }
}

class _GridDots extends CustomPainter {
  _GridDots(this.cell, this.rowH);

  final double cell, rowH;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF3A3A44);
    for (var x = 0; x <= Control.gridColumns; x++) {
      for (var y = 0.0; y * rowH < size.height; y++) {
        canvas.drawCircle(Offset(x * cell, y * rowH), 1.2, p);
      }
    }
  }

  @override
  bool shouldRepaint(_GridDots o) => o.cell != cell || o.rowH != rowH;
}

class _EmptyPage extends StatelessWidget {
  const _EmptyPage({required this.editing, this.onAdd});

  final bool editing;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: onAdd == null,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: K.panel,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: K.line),
                ),
                child: const Icon(Icons.tune_rounded, size: 34, color: K.acc),
              ),
              const SizedBox(height: 18),
              Text('An empty page', style: K.label(size: 20)),
              const SizedBox(height: 8),
              Text(
                'Open the explorer, pick a device and put its parameters here.',
                textAlign: TextAlign.center,
                style: K.label(size: 15, color: K.dim, weight: FontWeight.w400),
              ),
              if (onAdd != null) ...[
                const SizedBox(height: 18),
                KButton(
                  icon: Icons.add_rounded,
                  label: 'Add controls',
                  on: true,
                  onTap: onAdd,
                  size: 44,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
