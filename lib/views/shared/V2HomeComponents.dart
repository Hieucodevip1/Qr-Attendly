import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String homeText(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
String homeDate(DateTime date) {
  final weekdays=homeText('Thứ Hai|Thứ Ba|Thứ Tư|Thứ Năm|Thứ Sáu|Thứ Bảy|Chủ Nhật',
    'Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday').split('|');
  return '${weekdays[date.weekday-1]}, ${DateFormat('dd/MM/yyyy').format(date)}';
}
String homeInitials(String name) {
  final parts=name.trim().split(RegExp(r'\s+')).where((s)=>s.isNotEmpty).toList();
  if(parts.isEmpty)return 'QR';
  return (parts.length==1?parts.first.characters.take(2).toString():
    '${parts[parts.length-2].characters.first}${parts.last.characters.first}').toUpperCase();
}

/// A fixed white header shared by all four role workspaces.
class V2HomeHeader extends StatelessWidget {
  final String role;
  final VoidCallback onUtilities,onNotifications;
  final bool unread;
  const V2HomeHeader({super.key,required this.role,required this.onUtilities,required this.onNotifications,this.unread=false});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Material(color:p.panel,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Padding(padding:EdgeInsets.fromLTRB(WorkspaceLayout.pageInset(MediaQuery.sizeOf(context).width),8,8,8),
        child:Row(children:[
          const AuthBrandMark(size:37),const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('QR Attendly',style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w800)),
            Text(role,style:TextStyle(color:p.muted,fontSize:12)),
          ])),
          IconButton(key:const Key('open-utilities'),tooltip:homeText('Tiện ích','Utilities'),
            onPressed:onUtilities,icon:Icon(Icons.grid_view_outlined,color:p.ink,size:23)),
          IconButton(key:const Key('open-notifications'),tooltip:homeText('Thông báo','Notifications'),
            onPressed:onNotifications,icon:Stack(clipBehavior:Clip.none,children:[
              Icon(Icons.notifications_none_rounded,color:p.ink,size:25),
              if(unread)Positioned(right:0,top:0,child:Container(width:8,height:8,
                decoration:BoxDecoration(color:const Color(0xFFEB5B68),shape:BoxShape.circle,border:Border.all(color:p.panel)))),
            ])),
        ])),
      Divider(height:1,thickness:1,color:p.border),
    ]));
  }
}

class V2HomeGreeting extends StatelessWidget{
  final String name;
  final DateTime date;
  final String? role,subtitle;
  final VoidCallback? onProfile;
  const V2HomeGreeting({super.key,required this.name,required this.date,this.role,this.subtitle,this.onProfile});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(homeText('Chào $name!','Hello, $name!'),maxLines:3,overflow:TextOverflow.ellipsis,
          style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:24,height:1.15,letterSpacing:-.6)),
        const SizedBox(height:5),
        Text(subtitle==null?homeDate(date):'${homeDate(date)} · $subtitle',
          style:TextStyle(color:p.muted,fontSize:12.5,height:1.4)),
      ])),
      if(onProfile!=null)...[
        const SizedBox(width:8),InkWell(key:const Key('home-profile'),borderRadius:BorderRadius.circular(30),onTap:onProfile,
          child:Container(width:48,height:48,alignment:Alignment.center,
            decoration:BoxDecoration(color:p.accentSoft,shape:BoxShape.circle,border:Border.all(color:p.border)),
            child:Text(homeInitials(name),style:TextStyle(color:p.accent,fontWeight:FontWeight.w800,fontSize:16)))),
      ]else if(role!=null)...[
        const SizedBox(width:8),V2Badge(label:role!,color:p.muted),
      ],
    ]);
  }
}

class V2HomeHero extends StatelessWidget{
  final IconData icon;
  final String label,title,subtitle,button,status;
  final VoidCallback onTap;
  final IconData buttonIcon;
  const V2HomeHero({super.key,required this.icon,required this.label,required this.title,required this.subtitle,
    required this.button,required this.onTap,required this.buttonIcon,this.status=''});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return ClipRRect(borderRadius:BorderRadius.circular(20),child:ColoredBox(color:p.button,
      child:Stack(children:[
        Positioned(right:-55,top:-65,child:Container(width:220,height:220,decoration:BoxDecoration(
          shape:BoxShape.circle,border:Border.all(width:22,color:Colors.white.withValues(alpha:.065))))),
        Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Icon(icon,size:16,color:Colors.white70),const SizedBox(width:7),
            Expanded(child:Text(label,style:const TextStyle(color:Colors.white,fontSize:12)))]),
          const SizedBox(height:12),
          Text(title,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:22,height:1.2)),
          const SizedBox(height:5),Text(subtitle,style:const TextStyle(color:Colors.white,fontSize:13)),
          const SizedBox(height:14),
          Wrap(spacing:10,runSpacing:8,alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
            FilledButton.icon(onPressed:onTap,icon:Icon(buttonIcon,size:17),label:Text(button),
              style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:p.button,
                minimumSize:const Size(48,44),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(11)))),
            if(status.isNotEmpty)Text(status,style:const TextStyle(color:Colors.white,fontSize:11)),
          ]),
        ])),
      ])));
  }
}

/// Metrics follow the reference: icon box above label, large dark number.
/// Values are supplied by authorized callers; unavailable metrics stay "—".
class V2HomeMetrics extends StatelessWidget{
  final List<WorkspaceMetric> metrics;
  const V2HomeMetrics({super.key,required this.metrics});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return LayoutBuilder(builder:(context,b){
      final cols=b.maxWidth>=670?4:MediaQuery.textScalerOf(context).scale(1)>1.6?1:2;
      const gap=10.0;
      final width=(b.maxWidth-(cols-1)*gap)/cols;
      return Column(children:[
        for(var i=0;i<metrics.length;i+=cols)...[
          if(i>0)const SizedBox(height:gap),
          IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            for(var j=0;j<cols;j++)...[
              if(j>0)const SizedBox(width:gap),
              SizedBox(width:width,child:i+j>=metrics.length?null:V2Panel(child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                  V2IconBox(icon:metrics[i+j].icon,color:workspaceToneColor(context,metrics[i+j].tone),size:38),
                  const SizedBox(height:10),
                  Text(metrics[i+j].label,style:TextStyle(color:p.muted,fontSize:13)),
                  const SizedBox(height:3),
                  Text(metrics[i+j].value,style:TextStyle(color:p.ink,fontSize:25,fontWeight:FontWeight.w800,height:1.2)),
                ]))),
            ],
          ])),
        ],
      ]);
    });
  }
}

class V2HomeSectionTitle extends StatelessWidget{
  final String title;
  final String? action;
  final VoidCallback? onTap;
  const V2HomeSectionTitle({super.key,required this.title,this.action,this.onTap});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Row(children:[Expanded(child:Text(title,style:TextStyle(color:p.ink,fontSize:16,fontWeight:FontWeight.w800))),
      if(action!=null)TextButton(onPressed:onTap,child:Text(action!,style:TextStyle(color:p.accent,fontSize:13,fontWeight:FontWeight.w700)))]);
  }
}

class V2HomeUpdateRow extends StatelessWidget{
  final IconData icon;
  final String title,description;
  final VoidCallback? onTap;
  const V2HomeUpdateRow({super.key,required this.icon,required this.title,required this.description,this.onTap});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return InkWell(onTap:onTap,child:Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Row(children:[
      V2IconBox(icon:icon,size:38),const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:13.5)),
        const SizedBox(height:5),Text(description,style:TextStyle(color:p.muted,fontSize:12.5,height:1.4)),
      ])),
      if(onTap!=null)Icon(Icons.chevron_right_rounded,color:p.muted,size:19),
    ])));
  }
}

class V2UtilitiesPage extends StatelessWidget{
  final String role;
  final List<Widget> groups;
  final Widget? bottomNavigationBar;
  const V2UtilitiesPage({super.key,required this.role,required this.groups,this.bottomNavigationBar});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,
      title:Text(homeText('Tiện ích','Utilities')),leading:const BackButton()),
      bottomNavigationBar:bottomNavigationBar,
      body:WorkspaceDetailList(children:[
        Text(homeText('Tiện ích','Utilities'),style:TextStyle(color:p.ink,fontSize:24,fontWeight:FontWeight.w800)),
        Text(homeText('Công cụ cho $role','Tools for $role'),style:TextStyle(color:p.muted,fontSize:13)),
        const SizedBox(height:20),
        for(final group in groups)...[group,const SizedBox(height:22)],
      ]));
  }
}

/// Detail pages retain the role's bottom navigation, with navigation callbacks
/// returning to the authenticated workspace before changing its selected tab.
class V2RoleNavigationBar extends StatelessWidget {
  final List<String> labels;
  final List<IconData> icons;
  final int selected;
  final int? primary;
  final ValueChanged<int> onSelected;
  const V2RoleNavigationBar({super.key,required this.labels,required this.icons,
    this.selected=-1,this.primary,required this.onSelected});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Material(color:p.panel,child:SafeArea(top:false,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Divider(height:1,color:p.border),
      Padding(padding:const EdgeInsets.symmetric(vertical:7,horizontal:3),child:Row(children:[
        for(var i=0;i<labels.length;i++)Expanded(child:Semantics(button:true,selected:selected==i,
          child:InkWell(key:ValueKey('v2-detail-nav-$i'),onTap:()=>onSelected(i),child:Column(mainAxisSize:MainAxisSize.min,children:[
            Container(width:46,height:36,decoration:BoxDecoration(color:primary==i?p.button:selected==i?p.accentSoft:Colors.transparent,
              borderRadius:BorderRadius.circular(13)),alignment:Alignment.center,
              child:Icon(icons[i],size:22,color:primary==i?Colors.white:selected==i?p.accent:p.muted)),
            const SizedBox(height:3),
            Text(labels[i],textAlign:TextAlign.center,style:TextStyle(fontSize:11,height:1.2,
              color:selected==i?p.accent:p.muted,fontWeight:selected==i?FontWeight.w700:FontWeight.w500)),
          ])))),
      ])),
    ])));
  }
}
