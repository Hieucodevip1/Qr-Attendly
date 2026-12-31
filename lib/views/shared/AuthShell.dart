import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/config/v2_design.dart';

/// Design tokens shared by the authentication flow and the workspace shell.
/// Values follow the QR Attendly Design Studio V2 prototype.
class AppDesign {
  static const Color brand = Color(0xFF2858DF);
  static const Color brandSoft = Color(0xFFE9EFFF);
  static const Color ink = Color(0xFF0D1B2E);
  static const Color muted = Color(0xFF65758B);
  static const Color line = Color(0xFFE5EAF1);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFF4F7FB);
  static const Color success = Color(0xFF16845D);
  static const Color warning = Color(0xFFA16A17);
  static const Color danger = Color(0xFFBE3C46);
  static const double radius = 16;
}

/// Local design system for authentication. It deliberately does not replace
/// the global theme (older screens still depend on its color semantics).
class AuthPalette {
  final Color background;
  final Color panel;
  final Color ink;
  final Color muted;
  final Color border;
  final Color field;
  final Color accent;
  final Color accentSoft;
  final Color button;
  final Color success;
  final Color warning;
  final Color danger;
  const AuthPalette({
    required this.background, required this.panel, required this.ink,
    required this.muted, required this.border, required this.field,
    required this.accent, required this.accentSoft, required this.button,
    this.success = AppDesign.success, this.warning = AppDesign.warning,
    this.danger = AppDesign.danger,
  });

  factory AuthPalette.of(BuildContext context) {
    final colors = V2Design.of(context);
    return AuthPalette(
      background: colors.background, panel: colors.surface,
      ink: colors.ink, muted: colors.muted,
      border: colors.line, field: colors.background,
      accent: colors.accent, accentSoft: colors.accentSoft,
      button: V2Design.brand,
      success: colors.success, warning: colors.warning,
      danger: colors.danger,
    );
  }
}

/// Full-bleed auth scaffold: back button + language toggle on top, content on
/// the page background (no card panel), matching Design Studio V2.
class AuthShell extends StatelessWidget {
  final Widget child;
  final bool showBack;
  final bool workspace;
  final bool centerVertically;
  final bool v2Entry;
  final bool flatWorkspace;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  const AuthShell({super.key, required this.child, this.showBack = true,
    this.trailing, this.workspace = false, this.centerVertically = false, this.v2Entry = false,
    this.flatWorkspace = false, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    if (flatWorkspace) {
      final content = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(17, 16, 17, 24),
            children: [child],
          ),
        ),
      );
      return Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(
          backgroundColor: p.panel, automaticallyImplyLeading: showBack,
          title: Row(children: [
            const AuthBrandMark(size: 34), const SizedBox(width: 10),
            const Expanded(child: Text('QR Attendly')),
          ]),
          actions: [if (trailing != null) trailing!],
        ),
        body: SafeArea(child: onRefresh == null ? content
            : RefreshIndicator(onRefresh: onRefresh!, color: p.accent, child: content)),
      );
    }
    return Scaffold(
      // Auth screens use the white/light surface background like the V2 design
      // (AuthEntryShell uses p.panel too); tinted p.background stays for flatWorkspace.
      backgroundColor: p.panel,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final horizontal = v2Entry || constraints.maxWidth < 380 ? 18.0 : 24.0;
          final content = SingleChildScrollView(
            physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(horizontal, v2Entry ? 20 : 6, horizontal, v2Entry ? 20 : 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - (v2Entry ? 40 : 34)).clamp(0.0, double.infinity).toDouble(),
              ),
              child: Align(
                alignment: centerVertically || (v2Entry && constraints.maxWidth < 768)
                    ? Alignment.center : Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: workspace ? 1040 : v2Entry ? 470 : 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [
                        if (showBack)
                          AuthBackButton(color: p.ink)
                        else
                          const SizedBox(width: 40, height: 40),
                        const Spacer(),
                        if (trailing != null) trailing! else const AuthLanguageToggle(),
                      ]),
                      SizedBox(height: v2Entry ? 25 : 10),
                      child,
                    ],
                  ),
                ),
              ),
            ),
          );
          return onRefresh == null
              ? content
              : RefreshIndicator(onRefresh: onRefresh!, color: p.accent, child: content);
        }),
      ),
    );
  }
}

class AuthBackButton extends StatelessWidget {
  final Color color;
  const AuthBackButton({super.key, required this.color});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: () { Navigator.maybePop(context); },
        icon: Icon(Icons.arrow_back_rounded, color: color, size: 22),
        visualDensity: VisualDensity.compact,
      );
}

/// Compact VI | EN segmented toggle used in the top-right corner.
class AuthLanguageToggle extends StatelessWidget {
  const AuthLanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<LocaleController>()) return const SizedBox.shrink();
    final p = AuthPalette.of(context);
    final locale = Get.find<LocaleController>();
    return Obx(() {
      final vi = locale.currentLocale.value.languageCode == 'vi';
      return Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _button(p, 'VI', vi, () => locale.setLocale(LocaleController.vietnameseLocale)),
          _button(p, 'EN', !vi, () => locale.setLocale(LocaleController.englishLocale)),
        ]),
      );
    });
  }

  Widget _button(AuthPalette p, String label, bool active, VoidCallback onTap) =>
      Material(
        color: active ? p.panel : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Text(label, style: TextStyle(fontSize: 11,
              fontWeight: FontWeight.w700, color: active ? p.accent : p.muted)),
          ),
        ),
      );
}

/// Approved Design Studio V2 logo 02: three outlined cells and a mint dot.
/// Drawn at logical sizes so the in-app mark does not depend on the legacy
/// launcher bitmap or its padding.
class AuthBrandMark extends StatelessWidget {
  final double size;
  const AuthBrandMark({super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final scale = size / 37;
    Widget cell({bool dot = false}) => Container(
      width: 9 * scale,
      height: 9 * scale,
      decoration: BoxDecoration(
        color: dot ? const Color(0xFF98EFCA) : Colors.transparent,
        border: dot ? null : Border.all(color: Colors.white, width: 1.7 * scale),
        borderRadius: BorderRadius.circular((dot ? 4.5 : 2) * scale),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        key: const Key('qr-attendly-logo-02'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF2555DB),
          borderRadius: BorderRadius.circular(11 * scale),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2555DB).withValues(alpha: .16),
              blurRadius: 9 * scale,
              offset: Offset(0, 3 * scale),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              cell(), SizedBox(width: 4 * scale), cell(),
            ]),
            SizedBox(height: 4 * scale),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              cell(), SizedBox(width: 4 * scale), cell(dot: true),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Compact, persistent form feedback, accessible without a global snackbar.
class AuthInlineFeedback extends StatelessWidget {
  final String message;
  final bool success;
  final VoidCallback? onDismiss;
  const AuthInlineFeedback({super.key, required this.message, this.success = false, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final foreground = success ? p.success : p.danger;
    final background = success
        ? (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF17352B) : const Color(0xFFEAF7F1))
        : (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF3A2228) : const Color(0xFFFBEDEE));
    return Semantics(liveRegion: true, child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: foreground.withValues(alpha: .25))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(success ? Icons.check_circle_outline : Icons.error_outline, color: foreground, size: 20),
        const SizedBox(width: 9),
        Expanded(child: Text(message, style: TextStyle(color: foreground, fontSize: 13, height: 1.4))),
        if (onDismiss != null) IconButton(
          onPressed: onDismiss, tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: Icon(Icons.close, color: foreground, size: 18),
          visualDensity: VisualDensity.compact,
        ),
      ]),
    ));
  }
}

/// Scrolls with the keyboard and caps the form width on desktop.
class AuthFormBody extends StatelessWidget {
  final List<Widget> children;
  const AuthFormBody({super.key, required this.children});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 540),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    )),
  );
}

class AuthEntryShell extends StatelessWidget {
  final Widget child;
  final String? title, subtitle;
  final bool showBack, backEnabled, centerBrand, showBrand, pinControls;
  final VoidCallback? onBack;
  const AuthEntryShell({super.key, required this.child, this.title, this.subtitle,
    this.showBack=true, this.backEnabled=true, this.centerBrand=false,
    this.showBrand=true, this.pinControls=false, this.onBack});

  static bool active(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AuthEntryScope>() != null;

  @override
  Widget build(BuildContext context) {
    final p=AuthPalette.of(context);
    final original=Theme.of(context);
    final shape=RoundedRectangleBorder(borderRadius:BorderRadius.circular(12));
    // Preserve the application's actual font in locally styled buttons.
    final labelStyle=original.textTheme.labelLarge??const TextStyle();
    final theme=original.copyWith(
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
        backgroundColor:p.button,foregroundColor:Colors.white,
        minimumSize:const Size(0,46),textStyle:labelStyle.copyWith(fontSize:14,fontWeight:FontWeight.w700),
        padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),shape:shape)),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
        foregroundColor:p.ink,minimumSize:const Size(0,46),
        textStyle:labelStyle.copyWith(fontSize:14,fontWeight:FontWeight.w700),
        padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),
        side:BorderSide(color:p.border),shape:shape)),
      textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(
        foregroundColor:p.accent,textStyle:labelStyle.copyWith(fontSize:13,fontWeight:FontWeight.w600),
        padding:const EdgeInsets.symmetric(horizontal:4,vertical:4))),
    );
    final controls=Row(children:[
      if(showBack)IconButton(tooltip:MaterialLocalizations.of(context).backButtonTooltip,
        onPressed:backEnabled ? (onBack ?? () { Navigator.maybePop(context); }) : null,
        iconSize:20,padding:EdgeInsets.zero,icon:Icon(Icons.arrow_back_rounded,color:p.ink)),
      const Spacer(),
      const _EntryLanguageSwitch(),
    ]);
    return Scaffold(
      key:const ValueKey('auth-entry-v2-surface'),
      backgroundColor:p.panel,
      body:SafeArea(child:Theme(data:theme,child:LayoutBuilder(builder:(context,limits){
        const horizontal=18.0;
        final content=Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          if(!pinControls)...[controls,const SizedBox(height:25)],
          if(showBrand)...[
            Align(alignment:centerBrand?Alignment.center:Alignment.centerLeft,
              child:const AuthBrandMark(size:37)),
            const SizedBox(height:20),
          ],
          if(title!=null)Text(title!,textAlign:centerBrand?TextAlign.center:TextAlign.start,
            style:TextStyle(color:p.ink,fontSize:24,fontWeight:FontWeight.w800,letterSpacing:-.65,height:1.2)),
          if(subtitle!=null)...[
            const SizedBox(height:8),
            Text(subtitle!,textAlign:centerBrand?TextAlign.center:TextAlign.start,
              style:TextStyle(color:p.muted,fontSize:12.5,height:1.5)),
          ],
          if(title!=null||subtitle!=null)const SizedBox(height:22),
          _AuthEntryScope(child:child),
        ]);
        return Column(children:[
          if(pinControls)Padding(padding:const EdgeInsets.symmetric(horizontal:horizontal),
            child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:470),child:controls)),
          Expanded(child:LayoutBuilder(builder:(context,body){
            return SingleChildScrollView(
              keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
              padding:const EdgeInsets.symmetric(horizontal:horizontal,vertical:20),
              child:ConstrainedBox(
                constraints:BoxConstraints(minHeight:(body.maxHeight-40).clamp(0.0,double.infinity).toDouble()),
                child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:470),child:content)),
              ),
            );
          })),
        ]);
      }))),
    );
  }
}

/// QIRI's approved blue glass robot mark, as drawn in Design Studio V2.
class AuthQiriMark extends StatelessWidget {
  final bool large;
  final bool small;
  const AuthQiriMark({super.key,this.large=false,this.small=false});
  @override
  Widget build(BuildContext context) {
    final size=large?113.0:small?38.0:51.0;
    return Semantics(label:'QIRI',image:true,child:Container(
      width:size,height:size,
      decoration:BoxDecoration(
        gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[Color(0xFFF7FFFF),Color(0xFFD8EBFF),Color(0xFFC2DDFF)],stops:[0,.65,1]),
        border:Border.all(color:Colors.white,width:2),
        borderRadius:BorderRadius.circular(large?35:small?12:17),
        boxShadow:[BoxShadow(color:const Color(0xFF2353B5).withValues(alpha:.17),
          blurRadius:large?26:12,offset:Offset(0,large?10:5))],
      ),
      child:Center(child:Container(width:size*.7,height:size*.5,
        decoration:BoxDecoration(color:const Color(0xFF1F3A83),
          borderRadius:BorderRadius.circular(large?24:small?7:10)),
        child:Stack(alignment:Alignment.center,children:[
          Row(mainAxisSize:MainAxisSize.min,children:[
            for(var i=0;i<2;i++)...[
              if(i>0)SizedBox(width:large?17:7),
              Container(width:large?11:small?4:5,height:large?18:small?6:9,
                decoration:BoxDecoration(color:const Color(0xFF8CE6FF),borderRadius:BorderRadius.circular(6),
                  boxShadow:[BoxShadow(color:const Color(0xFF87E9FF).withValues(alpha:.45),blurRadius:6)])),
            ],
          ]),
          Positioned(bottom:large?8:4,
            child:CustomPaint(size:Size(large?15:7,large?8:5),painter:const _QiriSmilePainter())),
        ]),
      )),
    ));
  }
}

class _QiriSmilePainter extends CustomPainter {
  const _QiriSmilePainter();
  @override
  void paint(Canvas canvas,Size size) {
    final paint=Paint()..color=const Color(0xFFA0E9FF)..style=PaintingStyle.stroke
      ..strokeWidth=(size.width>10?2:1.5)..strokeCap=StrokeCap.round;
    final path=Path()..moveTo(1,size.height*.3)
      ..quadraticBezierTo(size.width/2,size.height*1.15,size.width-1,size.height*.3);
    canvas.drawPath(path,paint);
  }
  @override
  bool shouldRepaint(covariant _QiriSmilePainter oldDelegate)=>false;
}

class _AuthEntryScope extends InheritedWidget{
  const _AuthEntryScope({required super.child});
  @override bool updateShouldNotify(_AuthEntryScope oldWidget)=>false;
}

class _EntryLanguageSwitch extends StatelessWidget{
  const _EntryLanguageSwitch();
  @override Widget build(BuildContext context){
    if(!Get.isRegistered<LocaleController>())return const SizedBox.shrink();
    final controller=Get.find<LocaleController>(),p=AuthPalette.of(context);
    return Obx(()=>Container(
      padding:const EdgeInsets.all(2),decoration:BoxDecoration(
        color:p.background,border:Border.all(color:p.border),borderRadius:BorderRadius.circular(8)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        for(final locale in [LocaleController.vietnameseLocale,LocaleController.englishLocale])
          Semantics(selected:controller.currentLocale.value==locale,button:true,
            label:locale.languageCode=='vi'?'Tiếng Việt':'English',
            child:InkWell(onTap:()=>controller.setLocale(locale),borderRadius:BorderRadius.circular(7),
              child:Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),
                decoration:BoxDecoration(color:controller.currentLocale.value==locale?p.panel:Colors.transparent,
                  borderRadius:BorderRadius.circular(7)),
                child:Text(locale.languageCode.toUpperCase(),style:TextStyle(fontWeight:FontWeight.w700,
                  color:controller.currentLocale.value==locale?p.accent:p.muted,fontSize:11))))),
      ]),
    ));
  }
}

/// Approved QR Attendly V2 mark (logo 02), shared with the launcher.
