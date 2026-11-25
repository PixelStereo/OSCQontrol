// The look of OSCQontrol: graphite, one accent, soft glows. The same tokens as the desktop application (so a page looks
// the same on every screen), with iOS manners: big radii, frosted bars, haptics.
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class K {
  K._();

  static const bg = Color(0xFF0E0E11);
  static const bg2 = Color(0xFF121215);
  static const panel = Color(0xFF1C1C21);
  static const panel2 = Color(0xFF25252B);
  static const panel3 = Color(0xFF2E2E36);
  static const line = Color(0xFF31313A);
  static const text = Color(0xFFECECF0);
  static const dim = Color(0xFF8A8A94);
  static const dim2 = Color(0xFF5E5E68);
  static const acc = Color(0xFF29C7E0);
  static const ok = Color(0xFF46C46A);
  static const bad = Color(0xFFE5564A);
  static const warn = Color(0xFFE5C14A);
  static const onAcc = Color(0xFF06222A);

  /// Accents a tile can take.
  static const accents = <String>[
    '#29c7e0',
    '#4c8dff',
    '#8b7cff',
    '#d36bff',
    '#ff5fa2',
    '#ff5b5b',
    '#ff9a3c',
    '#ffd23f',
    '#9be15d',
    '#46c46a',
    '#e8e8ee',
  ];

  static Color hex(String s, [Color fallback = acc]) {
    if (s.length != 7 || !s.startsWith('#')) return fallback;
    final v = int.tryParse(s.substring(1), radix: 16);
    return v == null ? fallback : Color(0xFF000000 | v);
  }

  static String toHex(Color c) {
    String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${h(c.r)}${h(c.g)}${h(c.b)}';
  }

  static const mono = TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: ['Courier', 'monospace'],
    fontSize: 10,
    color: dim,
    height: 1.25,
  );

  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle label({
    double size = 15,
    Color color = text,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    height: 1.15,
    decoration: TextDecoration.none,
  );

  static TextStyle value({double size = 13, Color color = text}) => TextStyle(
    fontSize: size,
    color: color,
    fontWeight: FontWeight.w600,
    fontFeatures: tabular,
    height: 1.1,
    decoration: TextDecoration.none,
  );

  static TextStyle caption({double size = 11, Color color = dim}) => TextStyle(
    fontSize: size,
    color: color,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.3,
    height: 1.2,
    decoration: TextDecoration.none,
  );

  static List<BoxShadow> glow(
    Color c, {
    double blur = 14,
    double alpha = 0.55,
  }) => [
    BoxShadow(
      color: c.withValues(alpha: alpha),
      blurRadius: blur,
    ),
  ];

  static void tick() => HapticFeedback.selectionClick();
  static void bump() => HapticFeedback.lightImpact();
  static void thud() => HapticFeedback.mediumImpact();

  static ThemeData theme() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: acc,
          brightness: Brightness.dark,
        ).copyWith(
          primary: acc,
          onPrimary: onAcc,
          surface: panel,
          onSurface: text,
          error: bad,
        );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg2,
      dividerColor: line,
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x00000000),
      textTheme: Typography.material2021(platform: TargetPlatform.iOS).white
          .apply(bodyColor: text, displayColor: text),
      sliderTheme: const SliderThemeData(
        trackHeight: 3,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: panel,
        modalBackgroundColor: panel,
        surfaceTintColor: Color(0x00000000),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg2,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: acc),
        ),
      ),
    );
  }
}

/// A frosted bar: what is behind it shows blurred.
class Frosted extends StatelessWidget {
  const Frosted({
    super.key,
    required this.child,
    this.radius = 0,
    this.color,
    this.border = true,
  });

  final Widget child;
  final double radius;
  final Color? color;
  final bool border;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color ?? K.bg2.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(radius),
            border: border
                ? Border.all(color: K.line.withValues(alpha: 0.8), width: 0.7)
                : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A round or pill button of the chrome, with a pressed state.
class KButton extends StatefulWidget {
  const KButton({
    super.key,
    this.icon,
    this.label,
    this.onTap,
    this.on = false,
    this.size = 40,
    this.accent = K.acc,
    this.tooltip,
    this.wide = false,
    this.danger = false,
  });

  final IconData? icon;
  final String? label;
  final VoidCallback? onTap;
  final bool on, wide, danger;
  final double size;
  final Color accent;
  final String? tooltip;

  @override
  State<KButton> createState() => _KButtonState();
}

class _KButtonState extends State<KButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final fg = !enabled
        ? K.dim2
        : (widget.on ? K.onAcc : (widget.danger ? K.bad : K.text));
    final bg = widget.on ? widget.accent : (_down ? K.panel3 : K.panel2);
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null)
          Icon(widget.icon, size: widget.size * 0.5, color: fg),
        if (widget.icon != null && widget.label != null)
          const SizedBox(width: 6),
        if (widget.label != null)
          Text(widget.label!, style: K.label(size: 14, color: fg)),
      ],
    );
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      height: widget.size,
      constraints: BoxConstraints(minWidth: widget.size),
      padding: EdgeInsets.symmetric(
        horizontal: widget.label != null || widget.wide ? 14 : 0,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.size / 2.6),
        border: Border.all(
          color: widget.on ? widget.accent : K.line,
          width: 0.8,
        ),
        boxShadow: widget.on
            ? K.glow(widget.accent, blur: 10, alpha: 0.35)
            : null,
      ),
      alignment: Alignment.center,
      child: child,
    );
    final tip = widget.tooltip;
    return Semantics(
      button: true,
      label: tip ?? widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTap: enabled
            ? () {
                K.tick();
                widget.onTap!();
              }
            : null,
        child: box,
      ),
    );
  }
}
