// What a computer adds to the fingers: a mouse and a keyboard. Cmd on a Mac, Ctrl elsewhere (either is taken).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';

bool get isComputer => switch (defaultTargetPlatform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};

bool get commandHeld =>
    HardwareKeyboard.instance.isMetaPressed ||
    HardwareKeyboard.instance.isControlPressed;
bool get shiftHeld => HardwareKeyboard.instance.isShiftPressed;
bool get altHeld => HardwareKeyboard.instance.isAltPressed;

/// The keyboard of the page: edit mode, the side panel, undo and redo, the clipboard, delete. A text field keeps its keys.
class PageShortcuts extends StatefulWidget {
  const PageShortcuts({
    super.key,
    required this.app,
    required this.onSidebar,
    required this.child,
  });

  final AppState app;
  final VoidCallback onSidebar;
  final Widget child;

  @override
  State<PageShortcuts> createState() => _PageShortcutsState();
}

// The keys are taken from the keyboard itself, not from the focus: after a click out of a text field, the focus is
// nowhere under the page.
class _PageShortcutsState extends State<PageShortcuts> {
  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  bool _key(KeyEvent e) {
    // a dialog or a sheet over the page keeps the keyboard to itself
    if (e is! KeyDownEvent || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final k = e.logicalKey;
    if (commandHeld && !altHeld) {
      if (k == LogicalKeyboardKey.keyE) {
        app.setEditing(!app.editing);
      } else if (k == LogicalKeyboardKey.keyK || k == LogicalKeyboardKey.keyB) {
        widget.onSidebar();
      } else if (k == LogicalKeyboardKey.keyZ) {
        shiftHeld ? app.redo() : app.undo();
      } else if (k == LogicalKeyboardKey.keyY) {
        app.redo();
      } else if (app.editing && k == LogicalKeyboardKey.keyA) {
        app.selectAll();
      } else if (app.editing && k == LogicalKeyboardKey.keyC) {
        app.copySelected();
      } else if (app.editing && k == LogicalKeyboardKey.keyX) {
        app.copySelected(cut: true);
      } else if (app.editing && k == LogicalKeyboardKey.keyV) {
        app.paste();
      } else {
        return false;
      }
      return true;
    }
    if (app.editing &&
        (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace)) {
      app.removeSelected();
      return true;
    }
    if (app.editing && k == LogicalKeyboardKey.escape) {
      app.clearSelection();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
