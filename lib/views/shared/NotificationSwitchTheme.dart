import 'package:flutter/material.dart';

/// Scoped to Account V2 notification controls. The legacy app theme also
/// uses primary/onPrimary for backgrounds and text, so don't change it globally.
ThemeData notificationSwitchTheme(BuildContext context) {
  final base=Theme.of(context);
  final dark=base.brightness==Brightness.dark;
  return base.copyWith(switchTheme:SwitchThemeData(
    thumbColor:WidgetStateProperty.resolveWith((states){
      if(states.contains(WidgetState.disabled))return dark?const Color(0xFF94A3B8):const Color(0xFFCBD5E1);
      return Colors.white;
    }),
    trackColor:WidgetStateProperty.resolveWith((states){
      if(states.contains(WidgetState.disabled))return dark?const Color(0xFF334155):const Color(0xFFE2E8F0);
      if(states.contains(WidgetState.selected))return const Color(0xFF2563EB);
      return dark?const Color(0xFF64748B):const Color(0xFF94A3B8);
    }),
    trackOutlineColor:const WidgetStatePropertyAll(Colors.transparent),
    trackOutlineWidth:const WidgetStatePropertyAll(0.0),
  ));
}
