import 'package:flutter/material.dart';

ThemeData lightmode = _workspaceComponents(ThemeData(
  brightness: Brightness.light,

  //scafffold bk color
  scaffoldBackgroundColor: Color(0xFFF1F5FA),
  //colorscheme
  colorScheme: ColorScheme.light(
    primary: Color(0xFFF1F5FA), //scaffoldbc
    secondary: Colors.blue, //cards
    onPrimary: const Color(0xFF13263D), //texts
    onSecondary: Colors.white, //textfields/card
    onSecondaryContainer: const Color(0xFF2858DF), //signbuttons
    onPrimaryContainer: Colors.teal, //student role
    onPrimaryFixed: Colors.grey, //svg nav
    onSecondaryFixed: Colors.blue, //appbar
    onSecondaryFixedVariant: Colors.grey.shade50, //textfield signup
    onSurfaceVariant: Colors.black, //notification text
  ),
));
ThemeData darkmode = _workspaceComponents(ThemeData(
  brightness: Brightness.dark,

  //scaffold bk color
  scaffoldBackgroundColor: const Color(0xFF142033),
  //colorscheme
  colorScheme: ColorScheme.dark(
    primary: const Color(0xFF142033),
    secondary: const Color(0xFF1F2C40),
    onPrimary: const Color(0xFFE7EFFB),
    onSecondary: const Color(0xFF1F2C40),
    onSecondaryContainer: const Color(0xFF2858DF),
    onPrimaryContainer: Colors.teal,
    onPrimaryFixed: Colors.grey,
    onSecondaryFixed: Colors.grey.shade900,
    onSecondaryFixedVariant: Colors.grey.shade900,
    onSurfaceVariant: Colors.white, //notification text
  ),
));

// Preserve legacy primary/secondary roles used by old screens, while standard
// Material widgets share high-contrast controls in the new Account V2 pages.
ThemeData _workspaceComponents(ThemeData base){
  final dark=base.brightness==Brightness.dark;
  final action=dark?const Color(0xFFA3BCFF):const Color(0xFF2858DF);
  final button=dark?const Color(0xFF2858DF):const Color(0xFF2858DF);
  final ink=dark?const Color(0xFFE7EFFB):const Color(0xFF13263D);
  final panel=dark?const Color(0xFF1F2C40):Colors.white;
  final border=dark?const Color(0xFF364861):const Color(0xFFDFE7F1);
  final inputBorder=dark?const Color(0xFF8294AF):const Color(0xFF8797AC);
  final muted=dark?const Color(0xFFA8B8CE):const Color(0xFF54657A);
  final disabled=dark?const Color(0xFFA3B1C3):const Color(0xFF66778D);
  final error=dark?const Color(0xFFFCA5A5):const Color(0xFFB42318);
  final disabledFill=dark?const Color(0xFF18263A):const Color(0xFFF1F5FA);
  OutlineInputBorder inputOutline(Color color,{double width=1})=>OutlineInputBorder(
    borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:color,width:width));
  final inputLabel=WidgetStateTextStyle.resolveWith((states)=>TextStyle(
    color:states.contains(WidgetState.error)?error:
      states.contains(WidgetState.disabled)?disabled:
      states.contains(WidgetState.focused)?action:muted,
  ));
  final shape=RoundedRectangleBorder(borderRadius:BorderRadius.circular(14));
  return base.copyWith(
    appBarTheme:AppBarTheme(backgroundColor:base.scaffoldBackgroundColor,foregroundColor:ink,
      elevation:0,scrolledUnderElevation:0,titleTextStyle:TextStyle(color:ink,fontSize:19,fontWeight:FontWeight.w700)),
    cardTheme:CardThemeData(color:panel,elevation:0,margin:const EdgeInsets.symmetric(vertical:6),
      shape:RoundedRectangleBorder(side:BorderSide(color:border),borderRadius:BorderRadius.circular(16))),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(backgroundColor:button,foregroundColor:Colors.white,
      minimumSize:const Size(48,48),shape:shape,padding:const EdgeInsets.symmetric(horizontal:18,vertical:13))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(foregroundColor:action,
      side:BorderSide(color:border),minimumSize:const Size(48,48),shape:shape,padding:const EdgeInsets.symmetric(horizontal:14,vertical:12))),
    textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(foregroundColor:action,minimumSize:const Size(48,48),shape:shape)),
    // Do not inherit the legacy background-valued primary for text editing.
    textSelectionTheme:TextSelectionThemeData(cursorColor:action,
      selectionHandleColor:action,selectionColor:action.withValues(alpha:.27)),
    inputDecorationTheme:InputDecorationTheme(
      filled:true,fillColor:WidgetStateColor.resolveWith((states)=>
        states.contains(WidgetState.disabled)?disabledFill:panel),
      contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:16),
      labelStyle:inputLabel,floatingLabelStyle:inputLabel,
      hintStyle:TextStyle(color:muted),helperStyle:TextStyle(color:muted),
      errorStyle:TextStyle(color:error),prefixIconColor:muted,suffixIconColor:muted,
      border:inputOutline(inputBorder),enabledBorder:inputOutline(inputBorder),
      focusedBorder:inputOutline(action,width:2),disabledBorder:inputOutline(disabled),
      errorBorder:inputOutline(error),focusedErrorBorder:inputOutline(error,width:2),
    ),
  );
}
