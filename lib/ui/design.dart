import 'package:flutter/material.dart';

abstract final class FrodigyColors {
  static const canvas = Color(0xff101319);
  static const panel = Color(0xff191c22);
  static const row = Color(0xff1d2026);
  static const raised = Color(0xff272a31);
  static const hover = Color(0xff32353c);
  static const input = Color(0xff0b0e14);
  static const text = Color(0xffe1e2eb);
  static const muted = Color(0xffc1c7d3);
  static const quiet = Color(0xff8b919d);
  static const border = Color(0xff414751);
  static const primary = Color(0xffa4c9ff);
  static const onPrimary = Color(0xff00315d);
  static const primaryContainer = Color(0xff60a5fa);
  static const onPrimaryContainer = Color(0xff003a6b);
  static const success = Color(0xff45dfa4);
  static const onSuccess = Color(0xff003825);
  static const warning = Color(0xfffabd34);
  static const onWarning = Color(0xff412d00);
  static const danger = Color(0xffffb4ab);
  static const onDanger = Color(0xff690005);
  static const dangerContainer = Color(0xff93000a);
  static const onDangerContainer = Color(0xffffdad6);
  static const heatmapSurface = Color(0xff0d1117);
  static const heatmapBorder = Color(0xff30363d);
  static const heatmapLabel = Color(0xff8b949e);
  static const heatmap0 = Color(0xff161b22);
  static const heatmap1 = Color(0xff0e4429);
  static const heatmap2 = Color(0xff006d32);
  static const heatmap3 = Color(0xff26a641);
  static const heatmap4 = Color(0xff39d353);
}

ThemeData frodigyTheme() {
  const colors = ColorScheme.dark(
    surface: FrodigyColors.panel,
    onSurface: FrodigyColors.text,
    primary: FrodigyColors.primary,
    onPrimary: FrodigyColors.onPrimary,
    error: FrodigyColors.danger,
    onError: FrodigyColors.onDanger,
    outline: FrodigyColors.quiet,
    outlineVariant: FrodigyColors.border,
  );
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  );
  const fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
    borderSide: BorderSide(color: FrodigyColors.quiet),
  );
  final theme = ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: FrodigyColors.canvas,
    fontFamily: 'Geist',
    fontFamilyFallback: const ['Segoe UI'],
    visualDensity: VisualDensity.compact,
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: FrodigyColors.input,
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: FrodigyColors.primary, width: 2),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: FrodigyColors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: FrodigyColors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(48, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: shape,
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const BorderSide(color: FrodigyColors.canvas, width: 2)
                  : BorderSide.none,
            ),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            minimumSize: const Size(48, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: shape,
            foregroundColor: FrodigyColors.text,
            backgroundColor: FrodigyColors.raised,
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const BorderSide(color: FrodigyColors.primary, width: 2)
                  : const BorderSide(color: FrodigyColors.border),
            ),
          ),
    ),
    dividerColor: FrodigyColors.border,
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: const BorderSide(color: FrodigyColors.quiet),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? FrodigyColors.success
            : FrodigyColors.input,
      ),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineMedium: heading(28, 34, tracking: -.3),
      titleLarge: heading(20, 26, tracking: -.2),
      titleMedium: heading(16, 22, tracking: -.1),
      bodyMedium: const TextStyle(fontSize: 13.5, height: 20 / 13.5),
      bodySmall: const TextStyle(
        fontSize: 12,
        height: 17 / 12,
        color: FrodigyColors.muted,
      ),
      labelLarge: const TextStyle(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

TextStyle heading(double size, double line, {double tracking = 0}) => TextStyle(
  fontFamily: 'Space Grotesk',
  fontFamilyFallback: const ['Segoe UI'],
  fontSize: size,
  height: line / size,
  fontWeight: FontWeight.w600,
  letterSpacing: tracking,
);

const mono = TextStyle(
  fontFamily: 'Space Mono',
  fontFamilyFallback: ['Consolas'],
  fontSize: 12,
  height: 16 / 12,
);

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: FrodigyColors.panel,
      border: Border.all(color: FrodigyColors.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

class PanelHeading extends StatelessWidget {
  const PanelHeading(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
      ),
      ?action,
    ],
  );
}

class FrodigyLogo extends StatelessWidget {
  const FrodigyLogo({super.key, this.size = 24, this.framed = false});

  final double size;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/icons/transparent png.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Frodigy icon',
    );
    if (!framed) return image;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: FrodigyColors.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: FrodigyColors.border),
      ),
      child: Padding(padding: const EdgeInsets.all(6), child: image),
    );
  }
}

class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: FrodigyColors.input,
      border: Border.all(color: FrodigyColors.border),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        label,
        style: mono.copyWith(fontSize: 11, color: FrodigyColors.primary),
      ),
    ),
  );
}

class RowSurface extends StatelessWidget {
  const RowSurface({super.key, required this.child, this.selected = false});

  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    constraints: const BoxConstraints(minHeight: 40),
    decoration: BoxDecoration(
      color: selected ? FrodigyColors.raised : FrodigyColors.row,
      border: selected ? Border.all(color: FrodigyColors.primary) : null,
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );
}
