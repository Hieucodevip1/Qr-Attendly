import 'package:flutter/material.dart';

ThemeData lightmode = _workspaceComponents(ThemeData(
  brightness: Brightness.light,

  //scafffold bk color
  scaffoldBackgroundColor: Color(0xFFF0F4FF),
  //colorscheme
  colorScheme: ColorScheme.light(
    primary: Color(0xFFF0F4FF), //scaffoldbc
    secondary: Colors.blue, //cards
    onPrimary: Colors.black, //texts
    onSecondary: Colors.white, //textfields/card
    onSecondaryContainer: const Color(0xFF2563EB), //signbuttons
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
  scaffoldBackgroundColor: Colors.grey.shade900,
  //colorscheme
  colorScheme: ColorScheme.dark(
    primary: Colors.grey.shade900,
    secondary: Colors.grey.shade800,
    onPrimary: Colors.grey.shade300,
    onSecondary: Colors.grey.shade800,
    onSecondaryContainer: const Color(0xFF2563EB),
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
  final action=dark?const Color(0xFF91B7FF):const Color(0xFF1848B8);
  final button=dark?const Color(0xFF2454D3):const Color(0xFF1848B8);
  final ink=dark?const Color(0xFFF1F5F9):const Color(0xFF142236);
  final panel=dark?const Color(0xFF1B2635):Colors.white;
  final border=dark?const Color(0xFF3B4B60):const Color(0xFFDCE4EF);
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
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:14),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:border)),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:border)),
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:action,width:2))),
  );
}
