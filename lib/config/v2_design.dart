import 'package:flutter/material.dart';

/// Source: approved Design Studio V2, style.css (.app, .app.dark, .v2-*).
/// Values are logical pixels; physical device density and text scale are never
/// overridden. Touch targets remain at least 48 logical pixels.
abstract final class V2Design {
  static const fontFamily = 'Inter';
  static const brand = Color(0xFF2858DF);
  static const pageInset = 17.0;
  static const cardRadius = 16.0;
  static const cardPadding = 14.0;
  static const controlRadius = 12.0;
  static const controlHeight = 46.0;
  static const tapTarget = 48.0;
  static const tabRadius = 11.0;
  static const tabPadding = 4.0;
  static const iconBox = 36.0;
  static const navHeight = 70.0;
  static const headerHeight = 62.0;
  static const gap = 10.0;
  static const sectionGap = 20.0;
  static const titleSize = 17.0;
  static const headingSize = 24.0;
  static const bodySize = 14.0;
  static const captionSize = 12.0;

  static V2Colors colors(Brightness brightness) =>
      brightness == Brightness.dark ? V2Colors.dark : V2Colors.light;

  static V2Colors of(BuildContext context) =>
      colors(Theme.of(context).brightness);
}

@immutable
class V2Colors {
  final Color background, surface, ink, muted, line, accent, accentSoft;
  final Color success, warning, danger;
  const V2Colors({
    required this.background, required this.surface, required this.ink,
    required this.muted, required this.line, required this.accent,
    required this.accentSoft, required this.success, required this.warning,
    required this.danger,
  });

  static const light = V2Colors(
    background: Color(0xFFF4F7FB), surface: Colors.white,
    ink: Color(0xFF14253D), muted: Color(0xFF65758B),
    line: Color(0xFFE5EAF1), accent: V2Design.brand,
    accentSoft: Color(0xFFE9EFFF), success: Color(0xFF16845D),
    warning: Color(0xFFA16A17), danger: Color(0xFFBE3C46),
  );
  static const dark = V2Colors(
    background: Color(0xFF142033), surface: Color(0xFF1F2C40),
    ink: Color(0xFFE7EFFB), muted: Color(0xFFA8B8CE),
    line: Color(0xFF34445A), accent: Color(0xFFA3BCFF),
    accentSoft: Color(0xFF21376D), success: Color(0xFF6BDDA9),
    warning: Color(0xFFEDC477), danger: Color(0xFFFF9299),
  );

  BoxDecoration panel({bool shadow = true, double radius = V2Design.cardRadius}) =>
      BoxDecoration(color: surface,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow ? [
          BoxShadow(color: const Color(0xFF13263D).withValues(alpha: .028),
            blurRadius: 8, offset: const Offset(0, 2)),
        ] : const []);
}
