import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';

/// V2 surface shared by screens, no business data or permission logic.
class V2Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool shadow;
  final VoidCallback? onTap;
  const V2Panel({super.key, required this.child,
    this.padding = const EdgeInsets.all(V2Design.cardPadding),
    this.shadow = true, this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = V2Design.of(context);
    return DecoratedBox(decoration: p.panel(shadow: shadow), child: Material(
      color: Colors.transparent, borderRadius: BorderRadius.circular(V2Design.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    ));
  }
}

class V2IconBox extends StatelessWidget {
  final IconData icon;
  final double size, iconSize;
  final Color? color;
  const V2IconBox({super.key, required this.icon, this.size = V2Design.iconBox,
    this.iconSize = 20, this.color});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return Container(width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color == null ? p.accentSoft : Color.alphaBlend(color!.withValues(alpha:.12),p.surface),
        borderRadius: BorderRadius.circular(size >= 44 ? 15 : 11)),
      child: Icon(icon, size: iconSize, color: color ?? p.accent));
  }
}

class V2Badge extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;
  const V2Badge({super.key, required this.label, this.color, this.icon});
  @override
  Widget build(BuildContext context) {
    final p = V2Design.of(context);
    final foreground = color ?? p.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color == null ? p.accentSoft : Color.alphaBlend(foreground.withValues(alpha:.11),p.surface),
        borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 12, color: foreground), const SizedBox(width: 4)],
        Flexible(child: Text(label, style: TextStyle(fontSize: 11, color: foreground,
          fontWeight: FontWeight.w700, height: 1.3))),
      ]));
  }
}

class V2Tab {
  final String label;
  final Key? key;
  final VoidCallback? onTap;
  final bool selected;
  const V2Tab({required this.label, required this.selected, required this.onTap, this.key});
}

/// Actual segmented control rather than unrelated filter chips. Each button
/// retains its callback/key and exposes selected state to accessibility.
class V2Tabs extends StatelessWidget {
  final List<V2Tab> tabs;
  const V2Tabs({super.key, required this.tabs});
  @override
  Widget build(BuildContext context) {
    final p = V2Design.of(context);
    return Container(
      padding: const EdgeInsets.all(V2Design.tabPadding),
      decoration: p.panel(shadow: false, radius: V2Design.tabRadius),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children:[
        for (var i=0; i<tabs.length; i++) ...[
          if(i>0) const SizedBox(width:4),
          Expanded(child: Semantics(
            selected: tabs[i].selected, button: true, enabled: tabs[i].onTap != null,
            child: TextButton(
              key: tabs[i].key, onPressed: tabs[i].onTap,
              style: TextButton.styleFrom(
                backgroundColor: tabs[i].selected ? p.accentSoft : Colors.transparent,
                foregroundColor: tabs[i].selected ? p.accent : p.muted,
                minimumSize: const Size(0,44), tapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                textStyle: const TextStyle(fontFamily: V2Design.fontFamily, fontSize: 12, fontWeight: FontWeight.w700)),
              child: Text(tabs[i].label, textAlign: TextAlign.center),
            ),
          )),
        ],
      ]),
    );
  }
}

/// Empty/error/connection states have distinct text and real recovery actions.
class V2DataState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? detail, actionLabel;
  final VoidCallback? onAction;
  final bool error;
  const V2DataState({super.key, required this.icon, required this.title,
    this.detail, this.actionLabel, this.onAction, this.error = false});
  @override
  Widget build(BuildContext context) {
    final p = V2Design.of(context);
    return V2Panel(padding: const EdgeInsets.symmetric(horizontal:18, vertical:24),
      child: Column(mainAxisSize: MainAxisSize.min, children:[
        V2IconBox(icon:icon,size:52,iconSize:26,color:error?p.danger:null),
        const SizedBox(height:12),
        Text(title, textAlign:TextAlign.center,
          style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:16)),
        if(detail != null && detail!.isNotEmpty)...[
          const SizedBox(height:6),
          Text(detail!,textAlign:TextAlign.center,
            style:TextStyle(color:p.muted,fontSize:13,height:1.45)),
        ],
        if(onAction!=null && actionLabel!=null)...[
          const SizedBox(height:12),
          OutlinedButton(onPressed:onAction,child:Text(actionLabel!)),
        ],
      ]));
  }
}

/// A page-level heading shared by detail pages and in-dashboard routes.
class V2Heading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  const V2Heading({super.key, required this.title, this.subtitle, this.leading, this.trailing});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return Row(children:[
      if(leading!=null)...[leading!,const SizedBox(width:10)],
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Semantics(header:true,child:Text(title,style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w700,letterSpacing:-.45))),
        if(subtitle!=null && subtitle!.isNotEmpty)...[
          const SizedBox(height:3),Text(subtitle!,style:TextStyle(color:p.muted,fontSize:11)),
        ],
      ])),
      if(trailing!=null)trailing!,
    ]);
  }
}

/// Read-only label/value row. Does not render official fields as editable inputs.
class V2InformationRow extends StatelessWidget {
  final String label, value;
  const V2InformationRow({super.key, required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return LayoutBuilder(builder:(context,bounds){
      final labelText=Text(label,style:TextStyle(color:p.muted,fontSize:12));
      final valueText=SelectableText(value.isEmpty?'—':value,
        style:TextStyle(color:p.ink,fontSize:13,fontWeight:FontWeight.w600));
      return Padding(padding:const EdgeInsets.symmetric(vertical:9),
        child: bounds.maxWidth < 250 || MediaQuery.textScalerOf(context).scale(1)>1.3
          ? Column(crossAxisAlignment:CrossAxisAlignment.start,children:[labelText,const SizedBox(height:4),valueText])
          : Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Expanded(flex:4,child:labelText),const SizedBox(width:12),
              Expanded(flex:6,child:valueText),
            ]));
    });
  }
}

/// Section headings remain outside the surface, as in Design Studio V2.
/// The caller owns the data, field validation and callbacks.
class V2Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  const V2Section({super.key, required this.title, required this.children, this.trailing});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return Padding(padding:const EdgeInsets.only(bottom:12),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Semantics(header:true,child:Text(title,
            style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w700)))),
          if(trailing!=null)trailing!,
        ]),
        const SizedBox(height:8),
        V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children)),
      ]));
  }
}

enum V2NoticeTone { info, success, warning, danger }

/// Compact real feedback, never an additional success or permission grant.
class V2Notice extends StatelessWidget {
  final String message;
  final V2NoticeTone tone;
  final String? title;
  const V2Notice({super.key,required this.message,this.tone=V2NoticeTone.info,this.title});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    final (color,icon)=switch(tone){
      V2NoticeTone.info=>(p.accent,Icons.info_outline_rounded),
      V2NoticeTone.success=>(p.success,Icons.check_circle_outline),
      V2NoticeTone.warning=>(p.warning,Icons.warning_amber_rounded),
      V2NoticeTone.danger=>(p.danger,Icons.error_outline_rounded),
    };
    return Container(padding:const EdgeInsets.all(12),
      decoration:BoxDecoration(
        color:Color.alphaBlend(color.withValues(alpha:.08),p.surface),
        border:Border.all(color:Color.alphaBlend(color.withValues(alpha:.25),p.surface)),
        borderRadius:BorderRadius.circular(V2Design.controlRadius)),
      child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,color:color,size:21),const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(title!=null)...[
            Text(title!,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:14)),
            const SizedBox(height:4),
          ],
          Text(message,style:TextStyle(color:p.ink,fontSize:13,height:1.45)),
        ])),
      ]));
  }
}

/// Responsive mutually exclusive filters. Labels wrap, never scale down or clip.
class V2Filters extends StatelessWidget {
  final List<V2Tab> options;
  const V2Filters({super.key,required this.options});
  @override
  Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return Wrap(spacing:6,runSpacing:6,children:[
      for(final option in options)
        ChoiceChip(key:option.key,label:Text(option.label),selected:option.selected,
          showCheckmark:false,
          labelStyle:TextStyle(fontFamily:V2Design.fontFamily,fontSize:12,
            color:option.selected?p.accent:p.ink,fontWeight:FontWeight.w600),
          backgroundColor:p.surface,selectedColor:p.accentSoft,
          side:BorderSide(color:option.selected?p.accent:p.line),
          padding:const EdgeInsets.symmetric(horizontal:4,vertical:4),
          onSelected:option.onTap==null?null:(_)=>option.onTap!()),
    ]);
  }
}
