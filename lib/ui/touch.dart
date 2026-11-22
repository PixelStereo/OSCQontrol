// A surface that takes the finger at once, whatever is around it (a scroll view does not get it), and follows
// every finger on it by itself: what a control needs to be played with several fingers at once.
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

typedef TouchCallback = void Function(int pointer, Offset local, Size size);

class _Eager extends OneSequenceGestureRecognizer {
  _Eager();

  TouchCallback? onDown, onMove, onUp, onCancel;
  Size size = Size.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onDown?.call(event.pointer, event.localPosition, size);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      onMove?.call(event.pointer, event.localPosition, size);
    } else if (event is PointerUpEvent) {
      onUp?.call(event.pointer, event.localPosition, size);
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      onCancel?.call(event.pointer, event.localPosition, size);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'eager touch';
}

class TouchSurface extends StatelessWidget {
  const TouchSurface({
    super.key,
    required this.child,
    this.onDown,
    this.onMove,
    this.onUp,
    this.onCancel,
    this.enabled = true,
  });

  final Widget child;
  final TouchCallback? onDown, onMove, onUp, onCancel;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(
          c.maxWidth.isFinite ? c.maxWidth : 0,
          c.maxHeight.isFinite ? c.maxHeight : 0,
        );
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _Eager: GestureRecognizerFactoryWithHandlers<_Eager>(
              () => _Eager(),
              (r) => r
                ..size = size
                ..onDown = onDown
                ..onMove = onMove
                ..onUp = onUp
                ..onCancel = onCancel ?? onUp,
            ),
          },
          child: child,
        );
      },
    );
  }
}

/// Counts taps close in time and place on a surface (a double tap puts a control back to its default).
class DoubleTap {
  DoubleTap({this.within = const Duration(milliseconds: 320), this.slop = 28});

  final Duration within;
  final double slop;
  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _where = Offset.zero;
  bool _moved = false;
  Offset _down = Offset.zero;

  void down(Offset p) {
    _down = p;
    _moved = false;
  }

  void move(Offset p) {
    if ((p - _down).distance > 8) _moved = true;
  }

  /// On pointer up: true when this was the second tap.
  bool up(Offset p) {
    if (_moved) {
      _at = DateTime.fromMillisecondsSinceEpoch(0);
      return false;
    }
    final now = DateTime.now();
    final again = now.difference(_at) < within && (p - _where).distance < slop;
    _at = again ? DateTime.fromMillisecondsSinceEpoch(0) : now;
    _where = p;
    return again;
  }
}

/// Follows one finger in global coordinates (a drag that must not be taken by a scroll view: a resize handle).
class GlobalDrag extends StatelessWidget {
  const GlobalDrag({
    super.key,
    required this.child,
    this.onStart,
    this.onUpdate,
    this.onEnd,
  });

  final Widget child;
  final void Function(Offset global)? onStart, onUpdate, onEnd;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _EagerGlobal: GestureRecognizerFactoryWithHandlers<_EagerGlobal>(
          () => _EagerGlobal(),
          (r) => r
            ..onStart = onStart
            ..onUpdate = onUpdate
            ..onEnd = onEnd,
        ),
      },
      child: child,
    );
  }
}

class _EagerGlobal extends OneSequenceGestureRecognizer {
  void Function(Offset global)? onStart, onUpdate, onEnd;
  int? _pointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onStart?.call(event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      onUpdate?.call(event.position);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointer = null;
      onEnd?.call(event.position);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'eager global drag';
}
