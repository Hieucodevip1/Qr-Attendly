import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';

final ThemeData lightmode = _workspaceTheme(Brightness.light);
final ThemeData darkmode = _workspaceTheme(Brightness.dark);

/// Keep legacy colorScheme aliases (some pre-V2 screens use primary as a
/// background), but do not let those aliases drive standard controls.
ThemeData _workspaceTheme(Brightness brightness) {
  final p = V2Design.colors(brightness);
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: V2Design.brand,
    brightness: brightness).copyWith(
      primary: p.background, onPrimary: p.ink,
      secondary: dark ? p.surface : Colors.blue, onSecondary: p.surface,
      onSecondaryContainer: V2Design.brand, onPrimaryContainer: Colors.teal,
      onPrimaryFixed: Colors.grey, onSecondaryFixed: dark ? Colors.grey.shade900 : Colors.blue,
      onSecondaryFixedVariant: dark ? Colors.grey.shade900 : Colors.grey.shade50,
      surface: p.surface, onSurface: p.ink, onSurfaceVariant: p.muted,
      primaryContainer: p.accentSoft, secondaryContainer: p.accentSoft,
      outline: p.muted, outlineVariant: p.line,
      error: p.danger,
    );
  final base = ThemeData(useMaterial3: true, brightness: brightness,
    colorScheme: scheme, fontFamily: V2Design.fontFamily,
    scaffoldBackgroundColor: p.background,
    visualDensity: VisualDensity.standard, materialTapTargetSize: MaterialTapTargetSize.padded);
  final text = base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink);
  final label = text.labelLarge!.copyWith(fontSize: 14, fontWeight: FontWeight.w700);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(V2Design.controlRadius));
  final disabled = dark ? const Color(0xFFA3B1C3) : const Color(0xFF66778D);
  OutlineInputBorder outline(Color color, {double width = 1}) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(V2Design.controlRadius),
    borderSide: BorderSide(color: color, width: width));
  final inputLabel = WidgetStateTextStyle.resolveWith((states) => TextStyle(
    color: states.contains(WidgetState.error) ? p.danger :
      states.contains(WidgetState.disabled) ? disabled :
      states.contains(WidgetState.focused) ? p.accent : p.muted,
    fontWeight: FontWeight.w500, fontSize: 13,
  ));
  final buttonPadding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10);
  return base.copyWith(
    textTheme: text.copyWith(
      titleLarge: text.titleLarge!.copyWith(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -.35),
      titleMedium: text.titleMedium!.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall!.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
      bodyLarge: text.bodyLarge!.copyWith(fontSize: V2Design.bodySize, height: 1.45),
      bodyMedium: text.bodyMedium!.copyWith(fontSize: V2Design.bodySize, height: 1.45),
      bodySmall: text.bodySmall!.copyWith(fontSize: 12, color: p.muted, height: 1.4),
      labelLarge: label, labelMedium: text.labelMedium!.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(backgroundColor: p.surface, foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
      toolbarHeight: V2Design.headerHeight, centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: V2Design.fontFamily, color: p.ink,
        fontSize: V2Design.titleSize, fontWeight: FontWeight.w700, letterSpacing: -.45),
      shape: Border(bottom: BorderSide(color: p.line))),
    cardTheme: CardThemeData(color: p.surface, surfaceTintColor: Colors.transparent,
      elevation: 0, margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(side: BorderSide(color: p.line),
        borderRadius: BorderRadius.circular(V2Design.cardRadius))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: V2Design.brand, foregroundColor: Colors.white,
      minimumSize: const Size(V2Design.tapTarget, V2Design.tapTarget),
      textStyle: label, shape: shape, padding: buttonPadding)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(
      backgroundColor: V2Design.brand, foregroundColor: Colors.white,
      minimumSize: const Size(V2Design.tapTarget, V2Design.tapTarget),
      elevation: 0, textStyle: label, shape: shape, padding: buttonPadding)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: p.ink, backgroundColor: p.surface, side: BorderSide(color: p.line),
      minimumSize: const Size(V2Design.tapTarget, V2Design.tapTarget),
      textStyle: label, shape: shape, padding: buttonPadding)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
      foregroundColor: p.accent, minimumSize: const Size(48,48),
      textStyle: label.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      shape: shape, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7))),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(
      foregroundColor: p.ink, minimumSize: const Size(48,48))),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(iconColor: p.accent, textColor: p.ink,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      minTileHeight: 48, minLeadingWidth: 24,
      titleTextStyle: TextStyle(fontFamily: V2Design.fontFamily, color: p.ink,
        fontSize: 14, fontWeight: FontWeight.w600),
      subtitleTextStyle: TextStyle(fontFamily: V2Design.fontFamily, color: p.muted,
        fontSize: 12, height: 1.4)),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: p.surface, selectedColor: p.accentSoft,
      secondarySelectedColor: p.accentSoft, side: BorderSide(color: p.line),
      showCheckmark: false, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      labelStyle: TextStyle(fontFamily: V2Design.fontFamily, color: p.ink, fontSize: 12,
        fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(fontFamily: V2Design.fontFamily, color: p.accent, fontSize: 12, fontWeight: FontWeight.w700),
      checkmarkColor: p.accent),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
        ? disabled : states.contains(WidgetState.selected) ? Colors.white : p.muted),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
        ? p.line : states.contains(WidgetState.selected) ? V2Design.brand : p.line),
      trackOutlineColor: WidgetStatePropertyAll(p.line)),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.disabled) ? p.line :
        states.contains(WidgetState.selected) ? V2Design.brand : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: BorderSide(color: p.muted), shape: RoundedRectangleBorder(borderRadius:BorderRadius.circular(4))),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((states) =>
      states.contains(WidgetState.disabled) ? disabled :
      states.contains(WidgetState.selected) ? p.accent : p.muted)),
    sliderTheme: base.sliderTheme.copyWith(activeTrackColor:p.accent,
      thumbColor:p.accent,inactiveTrackColor:p.line),
    datePickerTheme: DatePickerThemeData(backgroundColor:p.surface,surfaceTintColor:Colors.transparent,
      headerForegroundColor:p.ink,headerBackgroundColor:p.surface,
      dayForegroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.disabled)?disabled:
        states.contains(WidgetState.selected)?Colors.white:p.ink),
      dayBackgroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?V2Design.brand:Colors.transparent),
      todayForegroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?Colors.white:p.accent),
      todayBackgroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?V2Design.brand:p.accentSoft),
      todayBorder:BorderSide(color:p.accent),
      yearForegroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?Colors.white:p.ink),
      yearBackgroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?V2Design.brand:Colors.transparent)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent, linearTrackColor: p.accentSoft),
    floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: V2Design.brand,
      foregroundColor: Colors.white, elevation: 2),
    dialogTheme: DialogThemeData(backgroundColor: p.surface, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.surface, surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
    popupMenuTheme: PopupMenuThemeData(color: p.surface, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(V2Design.controlRadius),
        side: BorderSide(color: p.line))),
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.accent,
      selectionHandleColor: p.accent, selectionColor: p.accent.withValues(alpha: .27)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: WidgetStateColor.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? p.background : p.surface),
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
      labelStyle: inputLabel, floatingLabelStyle: inputLabel,
      hintStyle: TextStyle(color: p.muted, fontSize: 13),
      helperStyle: TextStyle(color: p.muted), errorStyle: TextStyle(color: p.danger),
      prefixIconColor: p.muted, suffixIconColor: p.muted,
      border: outline(p.line), enabledBorder: outline(p.line),
      focusedBorder: outline(p.accent, width: 2), disabledBorder: outline(p.line),
      errorBorder: outline(p.danger), focusedErrorBorder: outline(p.danger, width: 2)),
  );
}
