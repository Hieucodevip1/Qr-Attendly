import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

/// Management notifications are not exposed by the academic inbox API.
/// Never query another role or invent notifications.
class V2ManagementInboxPage extends StatefulWidget {
  final String uid,scope;
  final Widget? bottomNavigationBar,settingsNavigationBar;
  const V2ManagementInboxPage({super.key,required this.uid,required this.scope,this.bottomNavigationBar,this.settingsNavigationBar});
  @override State<V2ManagementInboxPage> createState()=>_V2ManagementInboxPageState();
}
class _V2ManagementInboxPageState extends State<V2ManagementInboxPage>{
  bool _unread=false;
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,
      title:Text(homeText('Thông báo','Notifications')),
      actions:[IconButton(tooltip:homeText('Đánh dấu tất cả đã đọc','Mark all read'),
        onPressed:null,icon:const Icon(Icons.check_circle_outline))]),
      bottomNavigationBar:widget.bottomNavigationBar,
      body:WorkspaceDetailList(children:[
        V2Panel(padding:const EdgeInsets.all(4),child:Row(children:[
          for(final unread in [false,true])Expanded(child:InkWell(
            onTap:()=>setState(()=>_unread=unread),borderRadius:BorderRadius.circular(10),
            child:Container(padding:const EdgeInsets.symmetric(vertical:13),decoration:BoxDecoration(
              color:_unread==unread?p.accentSoft:Colors.transparent,borderRadius:BorderRadius.circular(10)),
              child:Text(unread?homeText('Chưa đọc','Unread'):homeText('Tất cả','All'),
                textAlign:TextAlign.center,style:TextStyle(color:_unread==unread?p.accent:p.muted,fontWeight:FontWeight.w700))))),
        ])),
        const SizedBox(height:14),
        V2Panel(child:SizedBox(height:205,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
          const V2IconBox(icon:Icons.notifications_none,size:54),const SizedBox(height:16),
          Text(homeText('Chưa có nguồn thông báo quản trị','Management inbox not connected'),
            textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
          const SizedBox(height:8),
          Text(homeText('Thông báo sẽ xuất hiện khi dịch vụ được kết nối.','Notifications will appear when the service is connected.'),textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
        ]))),
        const SizedBox(height:12),
        OutlinedButton.icon(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
          V2ManagementNotificationSettings(uid:widget.uid,scope:widget.scope,bottomNavigationBar:widget.settingsNavigationBar))),
          icon:const Icon(Icons.settings_outlined),label:Text(homeText('Cài đặt thông báo','Notification settings'))),
      ]));
  }
}
class V2ManagementNotificationSettings extends StatefulWidget{
  final String uid,scope;
  final Widget? bottomNavigationBar;
  const V2ManagementNotificationSettings({super.key,required this.uid,required this.scope,this.bottomNavigationBar});
  @override State<V2ManagementNotificationSettings> createState()=>_V2ManagementNotificationSettingsState();
}
class _V2ManagementNotificationSettingsState extends State<V2ManagementNotificationSettings>{
  String get _key=>'managementNotification:${widget.uid}:${widget.scope}';
  final _values=<String,bool>{'enabled':true,'sync':false,'alerts':false,'sound':true};
  String _sound='default';
  @override void initState(){super.initState();try{final data=GetStorage().read(_key);
    if(data is Map){for(final k in _values.keys.toList()){if(data[k] is bool)_values[k]=data[k] as bool;}
      if(['default','silent'].contains(data['soundChoice']))_sound=data['soundChoice'] as String;}}catch(_){}}
  Future<void> _save()async{try{await GetStorage().write(_key,{..._values,'soundChoice':_sound});}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(homeText('Không lưu được cài đặt','Unable to save settings'))));}}
  Widget _switch(String key,String label,String subtitle)=>SwitchListTile(contentPadding:EdgeInsets.zero,
    title:Text(label,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text(subtitle),
    value:_values[key]!,onChanged:(v){setState(()=>_values[key]=v);_save();});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,
      title:Text(homeText('Thông báo và âm thanh','Notifications and sound'))),
      bottomNavigationBar:widget.bottomNavigationBar,
      body:WorkspaceDetailList(children:[
        V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _switch('enabled',homeText('Bật thông báo','Enable notifications'),homeText('Thông báo trong phạm vi quản lý','Notifications in management scope')),
          Divider(color:p.border),_switch('sync',homeText('Đồng bộ dữ liệu','Data sync'),homeText('Lỗi hoặc hoàn tất đồng bộ','Sync errors or completion')),
          Divider(color:p.border),_switch('alerts',homeText('Cảnh báo hệ thống','System alerts'),homeText('Sự kiện cần xử lý','Events requiring attention')),
          Divider(color:p.border),_switch('sound',homeText('Âm thanh','Sound'),homeText('Âm thanh khi được cấp quyền','Sound when permitted')),
          Divider(color:p.border),Text(homeText('Âm thanh','Sound'),style:const TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(initialValue:_sound,isExpanded:true,items:[
            DropdownMenuItem(value:'default',child:Text(homeText('Mặc định','Default'))),
            DropdownMenuItem(value:'silent',child:Text(homeText('Im lặng','Silent'))),
          ],onChanged:_values['sound']==false?null:(v){if(v!=null){setState(()=>_sound=v);_save();}}),
        ])),const SizedBox(height:12),
        V2Notice(title:homeText('Quyền thiết bị','Device permissions'),
          message:homeText('Cài đặt được lưu cục bộ. Chưa kết nối dịch vụ thông báo quản trị, không gửi push thật.',
            'Settings are saved locally. Management notifications are not connected; no actual push is sent.')),
      ]));
  }
}
