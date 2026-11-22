// The fields of the inspector: a number, a slider with its value, a titled group, a row of choices.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/json.dart';
import '../core/mapping.dart';
import 'theme.dart';

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: K.caption(size: 11).copyWith(letterSpacing: 1),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: K.bg2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: K.line, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(footer!, style: K.caption(size: 11.5)),
            ),
        ],
      ),
    );
  }
}

/// A text field that keeps what is typed while the model changes under it.
class TextRow extends StatefulWidget {
  const TextRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.keyboard,
    this.hint,
    this.mono = false,
  });

  final String label, value;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboard;
  final String? hint;
  final bool mono;

  @override
  State<TextRow> createState() => _TextRowState();
}

class _TextRowState extends State<TextRow> {
  late final TextEditingController _c = TextEditingController(
    text: widget.value,
  );
  final _focus = FocusNode();

  @override
  void didUpdateWidget(TextRow old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: _c,
        focusNode: _focus,
        keyboardType: widget.keyboard,
        autocorrect: false,
        style: widget.mono
            ? K.mono.copyWith(fontSize: 13, color: K.text)
            : null,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// A number field: the value parses as a number, a wrong text leaves the value alone.
class NumberRow extends StatelessWidget {
  const NumberRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.width,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final w = TextRow(
      label: label,
      value: shortNumber(value),
      keyboard: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      onChanged: (s) {
        final v = double.tryParse(s.replaceAll(',', '.'));
        if (v != null && v.isFinite) onChanged(v);
      },
    );
    return width == null ? w : SizedBox(width: width, child: w);
  }
}

class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.format,
    this.accent = K.acc,
    this.divisions,
    this.onEnd,
  });

  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged;
  final VoidCallback? onEnd;
  final String Function(double)? format;
  final Color accent;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    final v = clampD(value, math.min(min, max), math.max(min, max));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: K.label(size: 14, weight: FontWeight.w500),
                ),
              ),
              Text(
                format?.call(v) ?? shortNumber(v),
                style: K.value(size: 13, color: K.dim),
              ),
            ],
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            thumbColor: accent,
            inactiveTrackColor: K.panel3,
            overlayColor: accent.withValues(alpha: 0.12),
          ),
          child: Slider(
            value: v,
            min: math.min(min, max),
            max: math.max(min, max),
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: (_) => onEnd?.call(),
          ),
        ),
      ],
    );
  }
}

class ChipRow<T> extends StatelessWidget {
  const ChipRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.label,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 0, 6),
            child: Text(
              label!,
              style: K.label(size: 14, weight: FontWeight.w500),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in options)
              ChoiceChip(
                label: Text(o.$2),
                selected: o.$1 == selected,
                onSelected: (_) => onSelected(o.$1),
              ),
          ],
        ),
      ],
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(label, style: K.label(size: 14.5, weight: FontWeight.w500)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: K.caption(size: 12)),
      value: value,
      onChanged: (v) {
        HapticFeedback.selectionClick();
        onChanged(v);
      },
    );
  }
}

/// A row of accent colors.
class AccentRow extends StatelessWidget {
  const AccentRow({super.key, required this.value, required this.onChanged});

  final String value; // '' is the default
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final hex in K.accents)
          GestureDetector(
            onTap: () => onChanged(hex == K.accents.first ? '' : hex),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: K.hex(hex),
                shape: BoxShape.circle,
                border: Border.all(
                  color: (value.isEmpty ? K.accents.first : value) == hex
                      ? K.text
                      : Colors.transparent,
                  width: 2.5,
                ),
                boxShadow: (value.isEmpty ? K.accents.first : value) == hex
                    ? K.glow(K.hex(hex), blur: 10, alpha: 0.5)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}
