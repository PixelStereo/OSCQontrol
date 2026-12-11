// A tile of the page: the card (name, value, reset), and inside it the widget of its control.
import 'package:material_ui/material_ui.dart';

import '../core/control.dart';
import '../core/mapping.dart';
import '../state/app_state.dart';
import 'controls/discrete.dart';
import 'controls/multi.dart';
import 'controls/sliders.dart';
import 'scope.dart';
import 'theme.dart';

Color accentOf(Control c) => c.accent.isEmpty ? K.acc : K.hex(c.accent);

/// The widget a control is played with.
Widget controlBody(ControlBodyArgs a) {
  final c = a.c;
  final w = c.widgetName;
  switch (c.kind) {
    case ControlKind.slider:
      switch (w) {
        case 'meter':
        case 'hmeter':
          return Meter(args: a, vertical: w == 'meter');
        case 'readout':
          return Readout(args: a);
        case 'graph':
          return GraphView(args: a);
        case 'knob':
          return Knob(args: a);
        case 'number':
          return NumberStepper(args: a);
        case 'slim':
        case 'vslim':
          return SlimFader(args: a, vertical: w == 'vslim');
        default:
          return SlabFader(args: a, vertical: w == 'vfader');
      }
    case ControlKind.toggle:
      return w == 'led' ? LedLamp(args: a) : SwitchTile(args: a);
    case ControlKind.choice:
      return switch (w) {
        'readout' => Readout(args: a),
        'menu' => ChoiceMenu(args: a),
        _ => ChoiceButtons(args: a),
      };
    case ControlKind.button:
      return w == 'led'
          ? LedLamp(args: a)
          : PushButton(args: a, tap: w == 'tap');
    case ControlKind.text:
      return TextTile(args: a);
    case ControlKind.color:
      return ColorTile(args: a);
    case ControlKind.pad:
      return XyPad(args: a);
    case ControlKind.points:
      return PointsPad(args: a);
    case ControlKind.multi:
      return MultiSlider(args: a, horizontal: w == 'hmulti');
    case ControlKind.adsr:
      return AdsrEditor(args: a);
    case ControlKind.group:
      return const SizedBox.shrink();
  }
}

/// What the header says of the value now.
String? headerValue(Control c, List<double> n) {
  if (n.isEmpty) return null;
  switch (c.kind) {
    case ControlKind.slider:
      final w = c.widgetName;
      return w == 'readout' ? null : fmtValue(c, n[0]);
    case ControlKind.pad:
      final s = c.step;
      return n.length > 1
          ? '${fmtNumber(n[0], s)}  ${fmtNumber(n[1], s)}'
          : null;
    case ControlKind.color:
      return rgbToHex(c.rgb).toUpperCase();
    default:
      return null;
  }
}

class ControlTile extends StatelessWidget {
  const ControlTile({
    super.key,
    required this.control,
    required this.editing,
    required this.selected,
    this.dragging = false,
  });

  final Control control;
  final bool editing, selected, dragging;

  @override
  Widget build(BuildContext context) {
    final c = control;
    if (c.isGroup) {
      return _Section(control: c, editing: editing, selected: selected);
    }
    final app = AppScope.of(context);
    final accent = accentOf(c);
    return Padding(
      padding: const EdgeInsets.all(4),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF202026), K.panel],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? accent
                : (c.signal ? accent.withValues(alpha: 0.45) : K.line),
            width: selected ? 2 : 1,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 16),
            if (dragging)
              const BoxShadow(
                color: Color(0x99000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: ListenableBuilder(
          listenable: app.engine.notifierOf(c.id),
          builder: (context, _) {
            final face = _Face(
              control: c,
              app: app,
              editing: editing,
              accent: accent,
            );
            if (app.store.isActive(c)) return face;
            // past the free limit: the widget is kept, it waits for the unlock
            return Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: 0.35, child: IgnorePointer(child: face)),
                IgnorePointer(
                  ignoring: editing,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: app.requestPaywall,
                    child: const Center(
                      child: Icon(Icons.lock_rounded, color: K.dim, size: 22),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({
    required this.control,
    required this.app,
    required this.editing,
    required this.accent,
  });

  final Control control;
  final AppState app;
  final bool editing;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = control;
    final nums = app.engine.numbers(c);
    final value = headerValue(c, nums);
    final viewOnly = c.isViewWidget && c.kind == ControlKind.slider;
    final name = c.showName ? c.name : '';
    final hierarchy = c.showHierarchy ? c.hierarchy : '';
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 74;
        final tiny = box.maxHeight < 34;
        final narrow = box.maxWidth < 92;
        final showDetails = (value != null || c.signal) && !narrow;
        final stacked = !compact && name.isNotEmpty && hierarchy.isNotEmpty;
        final showHeader =
            !tiny && (name.isNotEmpty || hierarchy.isNotEmpty || showDetails);
        final args = ControlBodyArgs(
          c,
          app.engine,
          accent,
          nums,
          haptics: app.prefs.haptics,
          narrow: narrow,
        );
        final body = controlBody(args);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 10 : 12,
            compact ? 6 : 9,
            compact ? 10 : 12,
            compact ? 6 : 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stacked)
                Text(
                  hierarchy,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: K.caption(size: 12),
                ),
              if (showHeader)
                SizedBox(
                  height: compact ? 16 : 20,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: name,
                            children: [
                              if (!stacked && hierarchy.isNotEmpty)
                                TextSpan(
                                  text: name.isEmpty
                                      ? hierarchy
                                      : ' · $hierarchy',
                                  style: K.caption(size: compact ? 11 : 12),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: K.label(
                            size: compact ? 12 : 14.5,
                            color: compact ? K.dim : K.text,
                          ),
                        ),
                      ),
                      if (showDetails)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * 0.58,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (c.signal)
                                  Container(
                                    margin: const EdgeInsets.only(left: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: accent),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'SIGNAL',
                                      style: TextStyle(
                                        fontSize: 7.5,
                                        letterSpacing: 0.8,
                                        color: accent,
                                        fontWeight: FontWeight.w700,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ),
                                if (value != null) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    value,
                                    maxLines: 1,
                                    style: K.value(
                                      size: compact ? 11 : 13,
                                      color: compact ? K.dim : K.text,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (showHeader) SizedBox(height: compact ? 3 : 6),
              Expanded(
                child: IgnorePointer(
                  ignoring: editing || viewOnly,
                  child: body,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.control,
    required this.editing,
    required this.selected,
  });

  final Control control;
  final bool editing, selected;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(control);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? accent : K.line,
              width: selected ? 2 : 1,
            ),
          ),
          color: selected ? accent.withValues(alpha: 0.08) : null,
        ),
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(
          control.name.toUpperCase(),
          style: K
              .caption(size: 12, color: selected ? accent : K.dim)
              .copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2),
        ),
      ),
    );
  }
}
