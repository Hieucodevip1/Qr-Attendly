import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/services/WorkspacePush.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AttendancePages.dart';
import 'package:qr_attendly/views/shared/LeaveRequestsPage.dart';

class SchoolInboxPage extends StatefulWidget {
  final String uid,schoolId,role,schoolName;
  const SchoolInboxPage({super.key,required this.uid,required this.schoolId,required this.role,required this.schoolName});
  @override
  State<SchoolInboxPage> createState()=>_SchoolInboxPageState();
}
class _SchoolInboxPageState extends State<SchoolInboxPage> with WidgetsBindingObserver{
  late final SchoolInboxService _service=SchoolInboxService(uid:widget.uid,schoolId:widget.schoolId,role:widget.role);
  SchoolInbox? _inbox;
  bool _loading=false,_busy=false,_unreadOnly=false;
  String? _error;
  Timer? _timer;
  StreamSubscription<RemoteMessage>? _messages;

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    _timer=Timer.periodic(Duration(seconds:RestApiConfig.localDemo?20:60),(_){
      if(mounted&&ModalRoute.of(context)?.isCurrent==true)_load(quiet:true);
    });
    if(WorkspacePush.supported){
      _messages=FirebaseMessaging.onMessage.listen((m){if(m.data['type']=='qr_inbox')_load(quiet:true);});
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed)_load(quiet:true);
  }
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();_messages?.cancel();
    super.dispose();
  }
  Future<void> _load({bool quiet=false})async{
    if(_loading||_busy||!mounted)return;
    setState((){_loading=true;if(!quiet)_error=null;});
    try{
      final data=await _service.list();
      if(mounted)setState((){_inbox=data;_error=null;});
    }catch(_){
      if(mounted)setState((){_inbox=null;_error='inboxError'.tr;});
    }finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<bool> _change(Future<void> Function() action)async{
    if(_busy||_loading)return false;
    setState((){_busy=true;_error=null;});
    try{
      await action();
      return mounted;
    }catch(_){
      if(mounted)setState(()=>_error='inboxError'.tr);
      return false;
    }finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _setReminder(bool value)async{
    if(await _change(()=>_service.reminders(value)))await _load();
  }
  Future<void> _setPush(bool value)async{
    if(_busy||_loading)return;
    setState((){_busy=true;_error=null;});
    try{
      if(value){
        if(!await WorkspacePush.enable(widget.uid)&&mounted)setState(()=>_error='inboxPushPermission'.tr);
      }else{await WorkspacePush.disable(widget.uid);}
    }catch(_){if(mounted)setState(()=>_error='inboxPushError'.tr);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _open(SchoolNotification item,{bool markOnly=false})async{
    if(_loading||_busy)return;
    if(!item.read&&!await _change(()=>_service.read(item.id)))return;
    if(!mounted)return;
    if(!markOnly){
      Widget? page;
      if(item.type=='attendance_open'&&item.scanAvailable(DateTime.now())){
        page=AttendanceStudentPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:item.lessonId,lessonTitle:item.lessonTitle);
      }else if(item.type.startsWith('leave_')){
        page=LeaveLessonPage(uid:widget.uid,schoolId:widget.schoolId,role:widget.role,
          lessonId:item.lessonId,lessonTitle:item.lessonTitle);
      }else if(item.type=='lesson_reminder'){
        page=AttendanceLecturerPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:item.lessonId,lessonTitle:item.lessonTitle);
      }
      // A notification is never a QR credential; the scan/server still verify the session.
      if(page!=null){
        await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page!));
      }
    }
    if(mounted)await _load();
  }

  Widget _panel(AuthPalette p,Widget child)=>Container(
    decoration:BoxDecoration(color:p.panel,border:Border.all(color:p.border),borderRadius:BorderRadius.circular(18)),
    padding:const EdgeInsets.all(15),child:child);
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),data=_inbox;
    final disabled=_busy||_loading;
    final rows=data?.items.where((item)=>!_unreadOnly||!item.read).toList()??<SchoolNotification>[];
    return Scaffold(backgroundColor:p.background,
      appBar:AppBar(backgroundColor:p.background,foregroundColor:p.ink,
        leading:const BackButton(key:Key('dashboard-detail-back')),title:Text('dashboardNotifications'.tr),
        actions:[IconButton(onPressed:disabled?null:_load,tooltip:'workspaceRefresh'.tr,icon:const Icon(Icons.refresh))]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:RefreshIndicator(onRefresh:_load,child:ListView(
          physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(18),children:[
          Text(widget.schoolName,style:TextStyle(color:p.muted)),
          const SizedBox(height:12),
          if(RestApiConfig.localDemo)_panel(p,Row(children:[
            Icon(Icons.info_outline,color:p.accent),const SizedBox(width:10),
            Expanded(child:Text('inboxDemo'.tr,style:TextStyle(color:p.ink,fontSize:13))),
          ])),
          if(_loading||_busy)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:LinearProgressIndicator()),
          if(_error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:AuthInlineFeedback(message:_error!)),
          if(widget.role=='lecturer'&&data!=null)...[
            const SizedBox(height:10),
            _panel(p,SwitchListTile(contentPadding:EdgeInsets.zero,
              title:Text('inboxReminders'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
              subtitle:Text((data.schoolRemindersEnabled?'inboxReminderHint':'inboxReminderSchoolOff').tr,
                style:TextStyle(color:p.muted)),
              value:data.remindersEnabled&&data.schoolRemindersEnabled,
              onChanged:disabled||!data.schoolRemindersEnabled?null:_setReminder)),
          ],
          const SizedBox(height:10),
          if(WorkspacePush.supported)
            _panel(p,SwitchListTile(contentPadding:EdgeInsets.zero,
              title:Text('inboxPush'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
              subtitle:Text('inboxPushHint'.tr,style:TextStyle(color:p.muted)),
              value:WorkspacePush.optedIn(widget.uid),onChanged:disabled?null:_setPush))
          else if(!RestApiConfig.localDemo)_panel(p,Text('inboxMobileOnly'.tr,style:TextStyle(color:p.muted))),
          const SizedBox(height:18),
          if(data!=null)...[
            Wrap(spacing:8,runSpacing:8,children:[
              ChoiceChip(label:Text('recAll'.tr),selected:!_unreadOnly,onSelected:(_)=>setState(()=>_unreadOnly=false)),
              ChoiceChip(label:Text('inboxUnread'.trArgs([data.unread.toString()])),selected:_unreadOnly,
                onSelected:(_)=>setState(()=>_unreadOnly=true)),
            ]),
            const SizedBox(height:12),
            if(rows.isEmpty)_panel(p,Column(children:[
              Icon(Icons.notifications_none_rounded,color:p.muted,size:34),const SizedBox(height:10),
              Text('inboxEmpty'.tr,style:TextStyle(color:p.ink),textAlign:TextAlign.center),
            ])),
            for(final item in rows)Padding(padding:const EdgeInsets.only(bottom:10),child:_item(p,item,disabled)),
            if(data.truncated)Text('inboxLatestOnly'.tr,style:TextStyle(color:p.muted,fontSize:12)),
          ],
        ])),
      ))));
  }
  Widget _item(AuthPalette p,SchoolNotification item,bool disabled){
    final scan=item.scanAvailable(DateTime.now());
    final icon=switch(item.type){
      'attendance_open'=>Icons.qr_code_scanner_rounded,
      'lesson_reminder'=>Icons.alarm_rounded,
      'leave_approved'=>Icons.check_circle_outline,
      'leave_rejected'=>Icons.cancel_outlined,
      _=>Icons.event_note_outlined,
    };
    final actionable=item.type!='attendance_open'||scan;
    return _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:42,height:42,decoration:BoxDecoration(color:p.accentSoft,borderRadius:BorderRadius.circular(12)),
          child:Icon(icon,color:p.accent)),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(('inboxType_'+item.type).tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:16)),
          const SizedBox(height:4),
          Text(item.lessonTitle,style:TextStyle(color:p.ink)),
          const SizedBox(height:4),
          Text(DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt.toLocal()),style:TextStyle(color:p.muted,fontSize:12)),
        ])),
        if(!item.read)Container(width:9,height:9,margin:const EdgeInsets.only(top:7),
          decoration:BoxDecoration(color:p.accent,shape:BoxShape.circle)),
      ]),
      if(item.type=='attendance_open')Padding(padding:const EdgeInsets.only(top:10),
        child:Text((scan?'inboxScanHint':'inboxRoundClosed').tr,style:TextStyle(color:p.muted,fontSize:13))),
      if(actionable||!item.read)...[
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:6,children:[
          if(actionable)FilledButton(onPressed:disabled?null:()=>_open(item),
            style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
            child:Text((scan?'dashboardScan':item.type=='lesson_reminder'?'attOpen':'inboxView').tr)),
          if(!item.read)OutlinedButton(onPressed:disabled?null:()=>_open(item,markOnly:true),
            style:OutlinedButton.styleFrom(foregroundColor:p.accent,side:BorderSide(color:p.border)),
            child:Text('inboxRead'.tr)),
        ]),
      ],
    ]));
  }
}
