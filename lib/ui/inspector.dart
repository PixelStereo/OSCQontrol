// The settings of a tile: its name, widget, color, range, physics, filters, and the parameters it sends to.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/control.dart';
import '../core/json.dart';
import '../state/app_state.dart';
import 'explorer.dart';
import 'fields.dart';
import 'inspector_filters.dart';
import 'scope.dart';
import 'theme.dart';

/// Asks which parameter, by showing the explorer. Returns (device, path).
Future<(int, String)?> pickParam(BuildContext context, AppState app) {
  return showModalBottomSheet<(int, String)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.of(context).size.height * 0.9,
    ),
    builder: (ctx) => AppScope(
      app: app,
      child: Explorer(
        onPick: (scope, path) => Navigator.pop(ctx, (scope, path)),
      ),
    ),
  );
}

Future<void> showInspector(BuildContext context, AppState app, int id) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    barrierColor: const Color(0x66000000),
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.of(context).size.height * 0.88,
    ),
    builder: (ctx) => AppScope(
      app: app,
      child: InspectorPanel(id: id, onClose: () => Navigator.pop(ctx)),
    ),
  );
}

class InspectorPanel extends StatelessWidget {
  const InspectorPanel({
    super.key,
    required this.id,
    this.onClose,
    this.scroll,
  });

  /// The control shown; 0: what is selected.
  final int id;
  final VoidCallback? onClose;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final ids = id != 0 ? [id] : app.selected.toList();
        if (ids.isEmpty) return const _Nothing();
        if (ids.length > 1) {
          return _Several(app: app, ids: ids, onClose: onClose, scroll: scroll);
        }
        final c = app.store.byId(ids.first);
        if (c == null) return const _Nothing();
        return _One(app: app, c: c, onClose: onClose, scroll: scroll);
      },
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Text(
        'Tap a tile to see its settings.',
        textAlign: TextAlign.center,
        style: K.label(size: 15, color: K.dim, weight: FontWeight.w400),
      ),
    ),
  );
}

class _Several extends StatelessWidget {
  const _Several({
    required this.app,
    required this.ids,
    this.onClose,
    this.scroll,
  });

  final AppState app;
  final List<int> ids;
  final VoidCallback? onClose;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final cs = [for (final i in ids) ?app.store.byId(i)];
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 30),
      children: [
        _Header(
          title: '${cs.length} tiles',
          subtitle: 'Settings apply to all of them',
          onClose: onClose,
        ),
        SectionCard(
          title: 'Color',
          children: [
            AccentRow(
              value: cs.first.accent,
              onChanged: (a) {
                app.store.checkpoint();
                for (final c in cs) {
                  c.accent = a;
                }
                app.store.changed();
              },
            ),
          ],
        ),
        SectionCard(
          title: 'Tiles',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                KButton(
                  icon: Icons.copy_all_rounded,
                  label: 'Duplicate',
                  size: 42,
                  onTap: app.duplicateSelected,
                ),
                KButton(
                  icon: Icons.content_copy_rounded,
                  label: 'Copy',
                  size: 42,
                  onTap: () => app.copySelected(),
                ),
                KButton(
                  icon: Icons.content_cut_rounded,
                  label: 'Cut',
                  size: 42,
                  onTap: () => app.copySelected(cut: true),
                ),
                KButton(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete',
                  size: 42,
                  danger: true,
                  onTap: app.removeSelected,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.subtitle, this.onClose});

  final String title;
  final String? subtitle;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: K.label(size: 20),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null) Text(subtitle!, style: K.caption(size: 12)),
            ],
          ),
        ),
        if (onClose != null)
          IconButton(
            icon: const Icon(Icons.close_rounded, color: K.dim),
            onPressed: onClose,
          ),
      ],
    ),
  );
}

class _One extends StatelessWidget {
  const _One({required this.app, required this.c, this.onClose, this.scroll});

  final AppState app;
  final Control c;
  final VoidCallback? onClose;
  final ScrollController? scroll;

  void _set(void Function(Control c) f, {String key = ''}) =>
      app.update(c.id, f, coalesce: key);

  @override
  Widget build(BuildContext context) {
    final bound = c.boundParam.isNotEmpty;
    final numeric =
        c.kind == ControlKind.slider ||
        c.kind == ControlKind.multi ||
        c.kind == ControlKind.pad ||
        c.kind == ControlKind.points;
    // a signal's lamp is only a lamp
    final widgets = c.kind == ControlKind.button && c.signal
        ? const <String>[]
        : Control.widgetChoices[c.kind] ?? const <String>[];
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        _Header(title: c.name, subtitle: c.kind.title, onClose: onClose),
        SectionCard(
          title: 'Tile',
          children: [
            TextRow(
              label: 'Name',
              value: c.name,
              onChanged: (s) =>
                  _set((x) => x.name = s.isEmpty ? 'Control' : s, key: 'name'),
            ),
            if (!c.isGroup) ...[
              SwitchRow(
                label: 'Show name',
                value: c.showName,
                onChanged: (v) => _set((x) => x.showName = v),
              ),
              SwitchRow(
                label: 'Show OSC hierarchy',
                subtitle: c.hierarchy.isEmpty ? null : c.hierarchy,
                value: c.showHierarchy,
                onChanged: (v) => _set((x) => x.showHierarchy = v),
              ),
            ],
            if (widgets.length > 1) ...[
              const SizedBox(height: 6),
              ChipRow<String>(
                label: 'Widget',
                options: [
                  for (final w in widgets) (w, Control.widgetNames[w] ?? w),
                ],
                selected: c.widgetName,
                onSelected: (w) => _set((x) {
                  x.widget = w;
                  final (mw, mh) = x.minSize;
                  if (x.gw < mw) x.gw = mw;
                  if (x.gh < mh) x.gh = mh;
                }),
              ),
            ],
            const SizedBox(height: 10),
            Text('Color', style: K.label(size: 14, weight: FontWeight.w500)),
            const SizedBox(height: 8),
            AccentRow(
              value: c.accent,
              onChanged: (a) => _set((x) => x.accent = a),
            ),
            if (c.kind == ControlKind.group) ...[
              const SizedBox(height: 6),
              Text(
                'A section is a title on the page. What is on it moves with it.',
                style: K.caption(size: 12),
              ),
            ],
          ],
        ),
        if (bound || c.macro || c.signal) _talksTo(context),
        if (c.macro) MacroSection(app: app, c: c),
        if (numeric && c.kind != ControlKind.points ||
            c.kind == ControlKind.adsr)
          _range(context),
        if (c.kind == ControlKind.choice && !bound && !c.macro) _choices(),
        if (c.kind == ControlKind.multi) _multi(),
        if (c.kind == ControlKind.points) BallsSection(app: app, c: c),
        if (c.physical) PhysicsSection(app: app, c: c),
        if (c.kind == ControlKind.slider || c.kind == ControlKind.toggle)
          FiltersSection(app: app, c: c),
        SectionCard(
          title: 'Actions',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                KButton(
                  icon: Icons.copy_all_rounded,
                  label: 'Duplicate',
                  size: 42,
                  onTap: () {
                    app.select(c.id);
                    app.duplicateSelected();
                  },
                ),
                KButton(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete',
                  size: 42,
                  danger: true,
                  onTap: () {
                    onClose?.call();
                    app.removeControl(c.id);
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _talksTo(BuildContext context) {
    final bound = c.boundParam.isNotEmpty;
    return SectionCard(
      title: c.macro ? 'Sends to' : 'Talks to',
      footer: c.signal
          ? 'A signal the device emits: it is shown, never set.'
          : (c.readOnly && bound
                ? 'This parameter cannot be set: the tile shows it.'
                : null),
      children: [
        if (bound) ...[
          Text(
            c.boundLabel.isEmpty ? c.boundParam : c.boundLabel,
            style: K.mono.copyWith(fontSize: 12, color: K.text),
          ),
          if (c.boundParam2.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                c.boundParam2,
                style: K.mono.copyWith(fontSize: 12, color: K.text),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (c.kind != ControlKind.pad)
                KButton(
                  icon: Icons.swap_horiz_rounded,
                  label: 'Another address',
                  size: 40,
                  onTap: () async {
                    final p = await pickParam(context, app);
                    if (p != null) app.say(app.retarget(c.id, p.$1, p.$2));
                  },
                ),
              if (c.kind == ControlKind.slider ||
                  c.kind == ControlKind.toggle ||
                  c.kind == ControlKind.choice ||
                  c.kind == ControlKind.button)
                KButton(
                  icon: Icons.call_split_rounded,
                  label: 'Several parameters',
                  size: 40,
                  onTap: () {
                    if (app.toMulti(c.id)) {
                      app.say(
                        'Now it sends to several parameters: add more from the explorer',
                      );
                    }
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _range(BuildContext context) {
    final isAdsr = c.kind == ControlKind.adsr;
    final canOwn = c.boundParam.isNotEmpty && c.kind == ControlKind.slider;
    final locked = canOwn && !c.ownRange;
    return SectionCard(
      title: isAdsr ? 'Time' : 'Range',
      children: [
        if (isAdsr)
          SliderRow(
            label: 'Longest time',
            value: c.max,
            min: 0.1,
            max: 60,
            format: (v) => '${v.toStringAsFixed(1)} s',
            onChanged: (v) => _set((x) => x.max = tidy(v, 1), key: 'max'),
          )
        else ...[
          if (canOwn)
            SwitchRow(
              label: "Use the parameter's own range",
              subtitle: locked
                  ? 'The tile follows the device'
                  : 'The range below is yours',
              value: !c.ownRange,
              onChanged: (v) => _set((x) {
                x.ownRange = !v;
                if (v) app.engine.syncBound();
              }),
            ),
          if (!locked) ...[
            Row(
              children: [
                Expanded(
                  child: NumberRow(
                    label: 'Min',
                    value: c.min,
                    onChanged: (v) => _set((x) {
                      x.min = v;
                      if (x.max <= x.min) x.max = x.min + 1;
                      if (canOwn) x.ownRange = true;
                    }, key: 'min'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NumberRow(
                    label: 'Max',
                    value: c.max,
                    onChanged: (v) => _set((x) {
                      x.max = v > x.min ? v : x.min + 1;
                      if (canOwn) x.ownRange = true;
                    }, key: 'max'),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: NumberRow(
                    label: 'Step',
                    value: c.step,
                    onChanged: (v) => _set((x) {
                      x.step = clampD(
                        v,
                        1e-6,
                        math.max(1e-6, (x.max - x.min).abs()),
                      );
                      if (canOwn) x.ownRange = true;
                    }, key: 'step'),
                  ),
                ),
                const SizedBox(width: 10),
                if (c.kind == ControlKind.slider)
                  Expanded(
                    child: TextRow(
                      label: 'Unit',
                      value: c.unit,
                      onChanged: (s) => _set(
                        (x) => x.unit = s.length > 8 ? s.substring(0, 8) : s,
                        key: 'unit',
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (c.kind == ControlKind.slider)
            SliderRow(
              label: 'Gesture curve',
              value: math.log(c.curve) / math.ln10,
              min: -1,
              max: 1,
              format: (v) {
                final k = math.pow(10, v);
                return k > 1.05
                    ? 'Fine at the low end'
                    : (k < 0.95 ? 'Fine at the high end' : 'Linear');
              },
              onChanged: (v) => _set(
                (x) => x.curve = tidy(math.pow(10, v).toDouble(), 3),
                key: 'curve',
              ),
            ),
        ],
      ],
    );
  }

  Widget _choices() {
    return SectionCard(
      title: 'Choices',
      children: [
        for (var i = 0; i < c.choices.length; i++)
          Row(
            children: [
              Expanded(
                child: TextRow(
                  label: 'Choice ${i + 1}',
                  value: c.choices[i],
                  onChanged: (s) =>
                      _set((x) => x.choices[i] = s, key: 'choice$i'),
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.remove_circle_outline_rounded,
                  color: K.dim,
                ),
                onPressed: c.choices.length > 1
                    ? () => _set((x) => x.choices.removeAt(i))
                    : null,
              ),
            ],
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: KButton(
            icon: Icons.add_rounded,
            label: 'Add a choice',
            size: 38,
            onTap: () =>
                _set((x) => x.choices.add('Choice ${x.choices.length + 1}')),
          ),
        ),
      ],
    );
  }

  Widget _multi() {
    return SectionCard(
      title: 'Sliders',
      children: [
        SliderRow(
          label: 'How many',
          value: c.count.toDouble(),
          min: 2,
          max: 32,
          divisions: 30,
          format: (v) => v.round().toString(),
          onChanged: (v) => _set((x) {
            x.count = v.round();
            while (x.multi.length < x.count) {
              x.multi.add(x.def);
            }
            if (x.multi.length > x.count) x.multi = x.multi.sublist(0, x.count);
          }, key: 'count'),
        ),
      ],
    );
  }
}
