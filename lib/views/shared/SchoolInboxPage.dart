import 'dart:async';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:flutter/foundation.dart';
import 'package:qr_attendly/services/WorkspaceSound.dart';
import 'package:qr_attendly/views/shared/NotificationSwitchTheme.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/services/WorkspacePush.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AttendancePages.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/views/shared/LeaveRequestsPage.dart';
import 'package:qr_attendly/views/shared/SchoolSchedulePanel.dart';

enum InboxView { combined, inbox, settings }

class SchoolInboxPage extends StatefulWidget {
  final String uid,schoolId,role,schoolName;
  final SchoolInboxService? service;
  final InboxView view;
  final Widget? bottomNavigationBar,settingsNavigationBar;
  const SchoolInboxPage({super.key,required this.uid,required this.schoolId,required this.role,required this.schoolName,this.service,this.view=InboxView.combined,this.bottomNavigationBar,this.settingsNavigationBar});
  @override
  State<SchoolInboxPage> createState()=>_SchoolInboxPageState();
}
class _SchoolInboxPageState extends State<SchoolInboxPage> with WidgetsBindingObserver{
  late final SchoolInboxService _service=widget.service??SchoolInboxService(uid:widget.uid,schoolId:widget.schoolId,role:widget.role);
  SchoolInbox? _inbox;
  bool _loading=false,_busy=false,_unreadOnly=false,_pendingPushPermission=false;
  String? _error,_notice;
  InboxDeletion? _lastDeletion;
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
    if(state==AppLifecycleState.resumed){
      if(WorkspacePush.supported)unawaited(_resumeDevicePermission());
      else _load(quiet:true);
    }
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
      if(mounted){
        setState((){_inbox=data;_error=null;});
        WorkspaceSound.observe(widget.uid,widget.schoolId,widget.role,data);
      }
    }catch(_){
      if(mounted)setState((){_inbox=null;_error='inboxError'.tr;});
    }finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<T?> _mutate<T>(Future<T> Function() action)async{
    if(_busy||_loading||!mounted)return null;
    setState((){_busy=true;_error=null;_notice=null;});
    try{
      final result=await action();
      return mounted?result:null;
    }catch(_){
      if(mounted)setState(()=>_error='inboxError'.tr);
      return null;
    }finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<bool> _change(Future<void> Function() action)async=>
    await _mutate(()async{await action();return true;})==true;

  Future<void> _readAll()async{
    final result=await _mutate(_service.readAll);
    if(result==null||!mounted)return;
    setState(()=>_notice='inboxMarkedCount'.trArgs([result.count.toString()])+
      (result.hasMore?' ${'inboxMoreBatch'.tr}':''));
    await _load();
  }
  Future<void> _hide(SchoolNotification item)async{
    final result=await _mutate(()=>_service.hide(item.id));
    if(result==null||!mounted)return;
    setState(()=>_lastDeletion=result);
    await _load();
  }
  Future<void> _hideRead()async{
    if(_busy||_loading)return;
    final p=AuthPalette.of(context);
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      backgroundColor:p.panel,
      title:Text('inboxHideRead'.tr,style:TextStyle(color:p.ink)),
      content:Text('inboxHideReadConfirm'.tr,style:TextStyle(color:p.ink)),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),style:TextButton.styleFrom(foregroundColor:p.accent),
          child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),
          style:FilledButton.styleFrom(backgroundColor:const Color(0xFFB91C1C),foregroundColor:Colors.white),
          child:Text('inboxDelete'.tr)),
      ],
    ));
    if(confirm!=true||!mounted)return;
    final result=await _mutate(_service.hideRead);
    if(result==null||!mounted)return;
    setState((){
      if(result.count>0)_lastDeletion=result;
      else _notice='inboxNoRead'.tr;
    });
    await _load();
  }
  Future<void> _undo()async{
    final receipt=_lastDeletion;
    if(receipt==null)return;
    final result=await _mutate(()=>_service.restore(receipt));
    if(result==null||!mounted)return;
    setState((){
      _lastDeletion=null;
      _notice='inboxRestoredCount'.trArgs([result.count.toString()]);
    });
    await _load();
  }

  Widget _undoBar(AuthPalette p,InboxDeletion receipt,bool disabled)=>SafeArea(top:false,
    child:Material(color:p.panel,elevation:2,child:Padding(
      padding:const EdgeInsets.fromLTRB(16,10,8,10),
      child:Row(children:[
        Icon(Icons.check_circle_outline,color:p.accent,size:20),
        const SizedBox(width:9),
        Expanded(child:Text('inboxDeletedCount'.trArgs([receipt.count.toString()])+
          (receipt.hasMore?' ${'inboxMoreBatch'.tr}':''),style:TextStyle(color:p.ink))),
        TextButton(key:const Key('inbox-undo'),onPressed:disabled?null:_undo,
          style:TextButton.styleFrom(foregroundColor:p.accent,textStyle:const TextStyle(fontFamily:V2Design.fontFamily,fontWeight:FontWeight.w700)),
          child:Text('inboxUndo'.tr)),
        IconButton(tooltip:'inboxDismiss'.tr,onPressed:disabled?null:()=>setState(()=>_lastDeletion=null),
          icon:Icon(Icons.close,color:p.muted,size:19)),
      ]),
    )));

  Future<void> _setReminder(bool value)async{
    if(await _change(()=>_service.reminders(value)))await _load();
  }
  Future<void> _setLead(int? value)async{
    if(value!=null&&await _change(()=>_service.reminderMinutes(value)))await _load();
  }
  Future<void> _setOpenReminder(bool value)async{
    if(await _change(()=>_service.openReminder(value)))await _load();
  }
  Future<void> _setSound(String? mode)async{
    if(mode==null||_busy||_loading)return;
    setState((){_busy=true;_error=null;});
    try{await WorkspacePush.setSound(widget.uid,mode);}
    catch(_){if(mounted)setState(()=>_error='inboxSoundError'.tr);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _previewSound()async{
    final played=await WorkspaceSound.preview();
    if(mounted&&!played)setState(()=>_error='inboxSoundPreviewBlocked'.tr);
  }
  Widget _soundPanel(AuthPalette p,bool disabled){
    final mode=WorkspaceSound.mode(widget.uid);
    return _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('inboxSound'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:16)),
      const SizedBox(height:4),
      Text((kIsWeb?'inboxSoundWebHint':'inboxSoundNativeHint').tr,style:TextStyle(color:p.muted,fontSize:13)),
      if(widget.view==InboxView.settings)SwitchListTile(contentPadding:EdgeInsets.zero,
        title:Text(_t('Âm thanh thông báo','Notification sound')),value:mode!='silent',
        onChanged:disabled?null:(v)=>_setSound(v?'default':'silent')),
      Row(children:[
        Expanded(child:DropdownButton<String>(key:const Key('inbox-sound-mode'),isExpanded:true,value:mode,
          dropdownColor:p.panel,style:TextStyle(color:p.ink),
          items:[DropdownMenuItem(value:'default',child:Text('inboxSoundDefault'.tr)),
            DropdownMenuItem(value:'silent',child:Text('inboxSoundSilent'.tr))],
          onChanged:disabled?null:_setSound)),
        if(kIsWeb)IconButton(key:const Key('inbox-sound-preview'),tooltip:'inboxSoundPreview'.tr,
          color:p.accent,onPressed:disabled||mode=='silent'?null:_previewSound,
          icon:const Icon(Icons.volume_up_outlined)),
      ]),
    ]));
  }
  Future<void> _resumeDevicePermission()async{
    if(_busy||!mounted)return;
    try{
      final granted=await WorkspacePush.permissionGranted();
      if(!mounted)return;
      if(granted&&_pendingPushPermission&&!WorkspacePush.optedIn(widget.uid)){
        await _setPush(true);
        return;
      }
    }catch(_){}
    if(mounted)await _load(quiet:true);
  }
  Future<void> _setPush(bool value)async{
    if(_busy||_loading)return;
    setState((){_busy=true;_error=null;});
    try{
      if(value){
        _pendingPushPermission=true;
        final registered=await WorkspacePush.enable(widget.uid);
        if(WorkspacePush.consented(widget.uid)){
          await _service.enableReminderDefaults();
        }
        if(registered){
          _pendingPushPermission=false;
        }else if(mounted){
          final granted=await WorkspacePush.permissionGranted();
          if(!mounted)return;
          setState(()=>_error=(granted?'inboxPushError':'inboxPushPermission').tr);
          if(!granted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content:Text('permissionNoticeDenied'.tr),
            action:SnackBarAction(label:'permissionOpenSettings'.tr,
              onPressed:(){unawaited(openAppSettings().then<void>((_){}).catchError((Object _){}));})));
        }
      }else{
        _pendingPushPermission=false;
        await WorkspacePush.disable(widget.uid);
      }
    }catch(_){if(mounted)setState(()=>_error='inboxPushError'.tr);}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted&&value)await _load();
  }
  Future<void> _open(SchoolNotification item,{bool markOnly=false})async{
    if(_loading||_busy)return;
    if(!item.read&&!await _change(()=>_service.read(item.id)))return;
    if(!mounted)return;
    if(!markOnly){
      Widget? page;
      if(item.type=='attendance_open'&&item.scanAvailable(DateTime.now())){
        page=AttendanceStudentPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:item.lessonId,lessonTitle:item.lessonTitle,lessonContext:
          [item.lessonSectionCode,item.lessonRoom,widget.schoolName].where((value)=>value.isNotEmpty).join(' · '));
      }else if(item.type.startsWith('leave_')){
        page=LeaveLessonPage(uid:widget.uid,schoolId:widget.schoolId,role:widget.role,
          lessonId:item.lessonId,lessonTitle:item.lessonTitle);
      }else if(item.type=='schedule_reminder'||item.lessonChange){
        final p=AuthPalette.of(context);
        page=Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('inboxViewTimetable'.tr)),
          body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:SchoolSchedulePanel(
            uid:widget.uid,schoolId:widget.schoolId,role:widget.role,schoolName:widget.schoolName,
            focusLessonId:item.lessonId,focusStartAt:item.lessonStartAt))));
      }else if(item.type=='academic_risk'){
        page=AttendanceAnalyticsPage(uid:widget.uid,schoolId:widget.schoolId,role:widget.role,schoolName:widget.schoolName);
      }else if(item.type=='lesson_reminder'){
        page=AttendanceLecturerPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:item.lessonId,lessonTitle:item.lessonTitle,
          lessonContext:[item.lessonSectionCode,item.lessonRoom,widget.schoolName].where((value)=>value.isNotEmpty).join(' · '));
      }
      // A notification is never a QR credential; the scan/server still verify the session.
      if(page!=null){
        await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page!));
      }
    }
    if(mounted)await _load();
  }

  // Paint the panel on a real Material so SwitchListTile can render its
  // background and ink effects above the panel in both light and dark themes.
  Widget _panel(AuthPalette p,Widget child)=>V2Panel(child:child);
  String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
  Future<void> _openSettings()async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolInboxPage(
      uid:widget.uid,schoolId:widget.schoolId,role:widget.role,schoolName:widget.schoolName,
      service:widget.service,view:InboxView.settings,bottomNavigationBar:widget.settingsNavigationBar)));
    if(mounted)await _load();
  }
  Widget _compactItem(AuthPalette p,SchoolNotification item,bool disabled){
    final icon=switch(item.type){
      'attendance_open'=>Icons.qr_code_scanner_rounded,
      'lesson_reminder'||'schedule_reminder'=>Icons.notifications_none,
      'makeup_scheduled'=>Icons.event_available_outlined,
      'leave_approved'=>Icons.check_circle_outline,
      'academic_risk'=>Icons.warning_amber_rounded,
      _=>Icons.info_outline,
    };
    final colors=V2Design.of(context);
    final tone=switch(item.type){
      'leave_approved'||'makeup_scheduled'=>colors.success,
      'academic_risk'||'lesson_cancelled'=>colors.warning,
      _=>colors.accent,
    };
    return V2Panel(padding:EdgeInsets.zero,child:InkWell(
      onTap:disabled?null:()=>_open(item,markOnly:item.type=='attendance_open'&&!item.scanAvailable(DateTime.now())),
      onLongPress:disabled?null:()=>_hide(item),
      borderRadius:BorderRadius.circular(16),child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[
        V2IconBox(icon:icon,color:tone,size:38),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text((item.type=='schedule_reminder'&&widget.role=='lecturer'?'inboxType_teaching_reminder':'inboxType_'+item.type).tr,
            style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:14)),
          const SizedBox(height:4),Text(item.lessonTitle,style:TextStyle(color:p.muted)),
          if(item.lessonRoom.isNotEmpty)Text(item.lessonRoom,style:TextStyle(color:p.muted,fontSize:12)),
          Text(DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt.toLocal()),style:TextStyle(color:p.muted,fontSize:12)),
        ])),
        if(!item.read)Container(width:8,height:8,decoration:BoxDecoration(color:p.accent,shape:BoxShape.circle)),
      ]))));
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),data=_inbox;
    final disabled=_busy||_loading;
    final showSettings=widget.view!=InboxView.inbox,showInbox=widget.view!=InboxView.settings;
    final settingsTitle=Get.locale?.languageCode=='vi'?'Thông báo và âm thanh':'Notifications and sound';
    final rows=data?.items.where((item)=>!_unreadOnly||!item.read).toList()??<SchoolNotification>[];
    return Theme(data:notificationSwitchTheme(context),child:Scaffold(backgroundColor:p.background,
      appBar:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,
        leading:const BackButton(key:Key('dashboard-detail-back')),title:Text(showInbox?'dashboardNotifications'.tr:settingsTitle),
        actions:[
          IconButton(onPressed:disabled?null:_load,tooltip:'workspaceRefresh'.tr,icon:Icon(Icons.refresh,color:p.ink)),
          if(widget.view==InboxView.inbox)IconButton(key:const Key('inbox-mark-all'),
            tooltip:'inboxReadAll'.tr,icon:const Icon(Icons.check_circle_outline),
            onPressed:disabled||data==null||data.unread==0?null:_readAll),
          if(showInbox)PopupMenuButton<String>(key:const Key('inbox-actions'),enabled:!disabled&&data!=null&&data.items.isNotEmpty,
            color:p.panel,tooltip:'inboxActions'.tr,icon:Icon(Icons.more_vert,color:p.ink),
            onSelected:(action){if(action=='read')_readAll();else if(action=='hide')_hideRead();},
            itemBuilder:(_)=>[
              PopupMenuItem(value:'read',child:Row(children:[
                Icon(Icons.done_all,color:p.accent),const SizedBox(width:10),
                Expanded(child:Text('inboxReadAll'.tr,style:TextStyle(color:p.ink))),
              ])),
              PopupMenuItem(value:'hide',child:Row(children:[
                Icon(Icons.delete_outline,color:Theme.of(context).brightness==Brightness.dark?const Color(0xFFFCA5A5):const Color(0xFF991B1B)),
                const SizedBox(width:10),Expanded(child:Text('inboxHideRead'.tr,style:TextStyle(color:p.ink))),
              ])),
            ]),
        ]),
      bottomNavigationBar:_lastDeletion==null?widget.bottomNavigationBar:_undoBar(p,_lastDeletion!,disabled),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:RefreshIndicator(onRefresh:_load,child:ListView(
          physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(18),children:[
          if(widget.view!=InboxView.inbox)...[Text(widget.schoolName,style:TextStyle(color:p.muted)),const SizedBox(height:12)],
          if(RestApiConfig.localDemo&&widget.view!=InboxView.inbox)_panel(p,Row(children:[
            Icon(Icons.info_outline,color:p.accent),const SizedBox(width:10),
            Expanded(child:Text('inboxDemo'.tr,style:TextStyle(color:p.ink,fontSize:13))),
          ])),
          if(_loading||_busy)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:LinearProgressIndicator()),
          if(_error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:data==null?
            V2DataState(icon:Icons.cloud_off_outlined,title:_error!,error:true,actionLabel:'workspaceRefresh'.tr,onAction:disabled?null:_load):
            AuthInlineFeedback(message:_error!)),
          if(_notice!=null)Padding(padding:const EdgeInsets.only(top:8),child:AuthInlineFeedback(message:_notice!,success:true)),
          if(showSettings)...[
          if(data!=null)...[
            const SizedBox(height:10),
            V2Section(title:(widget.role=='lecturer'?'inboxReminders':'inboxStudentReminders').tr,children:[
              SwitchListTile(key:const Key('inbox-reminders'),contentPadding:EdgeInsets.zero,
                title:Text((widget.role=='lecturer'?'inboxReminders':'inboxStudentReminders').tr,
                  style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
                subtitle:Text((data.schoolRemindersEnabled?'inboxReminderHint':'inboxReminderSchoolOff').tr,
                  style:TextStyle(color:p.muted)),
                value:data.remindersEnabled&&data.schoolRemindersEnabled,
                onChanged:disabled||!data.schoolRemindersEnabled?null:_setReminder),
              if(data.remindersEnabled&&data.schoolRemindersEnabled)...[
                const SizedBox(height:8),
                Text('inboxReminderLead'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
                DropdownButton<int>(key:const Key('inbox-reminder-lead'),isExpanded:true,
                  value:data.reminderMinutes,dropdownColor:p.panel,style:TextStyle(color:p.ink),
                  items:reminderLeadOptions.map((minutes)=>DropdownMenuItem(value:minutes,
                    child:Text('inboxReminderMinutes'.trArgs([minutes.toString()])))).toList(),
                  onChanged:disabled?null:_setLead),
                if(widget.role=='lecturer')SwitchListTile(key:const Key('inbox-open-reminder'),
                  contentPadding:EdgeInsets.zero,
                  title:Text('inboxOpenReminder'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
                  subtitle:Text('inboxOpenReminderHint'.tr,style:TextStyle(color:p.muted)),
                  value:data.openReminderEnabled,onChanged:disabled?null:_setOpenReminder),
                Text('inboxClassReminderHint'.tr,style:TextStyle(color:p.muted,fontSize:13)),
              ],
            ]),
          ],
          const SizedBox(height:10),
          if(WorkspacePush.supported)
            V2Section(title:'inboxPush'.tr,children:[SwitchListTile(contentPadding:EdgeInsets.zero,
              title:Text('inboxPush'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
              subtitle:Text('inboxPushHint'.tr,style:TextStyle(color:p.muted)),
              value:WorkspacePush.optedIn(widget.uid),onChanged:disabled?null:_setPush)])
          else if(!RestApiConfig.localDemo)_panel(p,Text('inboxMobileOnly'.tr,style:TextStyle(color:p.muted))),
          if(WorkspacePush.soundSettingsAvailable)...[
            const SizedBox(height:10),_soundPanel(p,disabled),
          ],
          ],
          const SizedBox(height:18),
          if(showInbox&&data!=null)...[
            V2Tabs(tabs:[
              V2Tab(key:const Key('inbox-filter-all'),label:'inboxAll'.tr,
                selected:!_unreadOnly,onTap:()=>setState(()=>_unreadOnly=false)),
              V2Tab(key:const Key('inbox-filter-unread'),label:widget.view==InboxView.inbox?_t('Chưa đọc','Unread'):'inboxUnread'.trArgs([data.unread.toString()]),
                selected:_unreadOnly,onTap:()=>setState(()=>_unreadOnly=true)),
            ]),
            const SizedBox(height:12),
            if(rows.isEmpty&&widget.view==InboxView.inbox)V2Panel(child:SizedBox(height:200,
              child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                const V2IconBox(icon:Icons.notifications_none,size:54),const SizedBox(height:16),
                Text(_unreadOnly?_t('Bạn đã đọc tất cả','You have read everything'):_t('Chưa có thông báo','No notifications'),
                  textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
                const SizedBox(height:8),Text(_t('Thông báo mới sẽ xuất hiện tại đây.','New notifications appear here.'),
                  textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
              ]))) else if(rows.isEmpty)V2DataState(icon:Icons.notifications_none_rounded,title:'inboxEmpty'.tr),
            for(final item in rows)Padding(padding:const EdgeInsets.only(bottom:10),child:widget.view==InboxView.inbox?_compactItem(p,item,disabled):_item(p,item,disabled)),
            if(data.truncated)Text('inboxLatestOnly'.tr,style:TextStyle(color:p.muted,fontSize:12)),
          ],
          if(widget.view==InboxView.inbox)...[
            const SizedBox(height:8),OutlinedButton.icon(key:const Key('inbox-settings'),onPressed:_openSettings,
              icon:const Icon(Icons.settings_outlined),label:Text(_t('Cài đặt thông báo','Notification settings'))),
          ],
        ])),
      )))));
  }
  Widget _item(AuthPalette p,SchoolNotification item,bool disabled){
    final scan=item.scanAvailable(DateTime.now());
    final icon=switch(item.type){
      'attendance_open'=>Icons.qr_code_scanner_rounded,
      'lesson_reminder'=>Icons.alarm_rounded,
      'schedule_reminder'=>Icons.alarm_rounded,
      'lesson_cancelled'=>Icons.event_busy_outlined,
      'makeup_scheduled'=>Icons.event_available_outlined,
      'leave_approved'=>Icons.check_circle_outline,
      'leave_rejected'=>Icons.cancel_outlined,
      'academic_risk'=>Icons.warning_amber_rounded,
      _=>Icons.event_note_outlined,
    };
    final actionable=item.type!='attendance_open'||scan;
    final colors=V2Design.of(context);
    final tone=switch(item.type){
      'academic_risk'=>colors.warning,
      'leave_rejected'||'lesson_cancelled'=>colors.danger,
      'leave_approved'||'makeup_scheduled'=>colors.success,
      _=>colors.accent,
    };
    return _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        V2IconBox(icon:icon,size:38,color:tone),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text((item.type=='schedule_reminder'&&widget.role=='lecturer'?'inboxType_teaching_reminder':'inboxType_'+item.type).tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:14)),
          const SizedBox(height:4),
          Text(item.lessonTitle,style:TextStyle(color:p.ink)),
          if(item.type=='academic_risk')Text('inboxRiskSnapshot'.trArgs(['${item.riskPercent}','${item.riskThreshold}','${item.riskCounted}']),style:TextStyle(color:p.muted)),
          if(item.lessonSectionCode.isNotEmpty)
            Text(item.lessonSectionCode,style:TextStyle(color:p.muted)),
          if(item.lessonStartAt!=null)
            Text('inboxLessonStarts'.trArgs([DateFormat('dd/MM/yyyy HH:mm').format(item.lessonStartAt!.toLocal())]),
              style:TextStyle(color:p.ink)),
          if(item.lessonRoom.isNotEmpty)Text('${'ttRoom'.tr}: ${item.lessonRoom}',style:TextStyle(color:p.ink)),
          if(item.changeReason.isNotEmpty)Text('${'lessonChangeReason'.tr}: ${item.changeReason}',style:TextStyle(color:p.ink)),
          const SizedBox(height:4),
          Text(DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt.toLocal()),style:TextStyle(color:p.muted,fontSize:12)),
        ])),
        if(!item.read)Container(width:8,height:8,margin:const EdgeInsets.only(top:7),
          decoration:BoxDecoration(color:p.accent,shape:BoxShape.circle)),
        IconButton(key:ValueKey('inbox-delete-${item.id}'),tooltip:'inboxDelete'.tr,
          onPressed:disabled?null:()=>_hide(item),
          icon:Icon(Icons.delete_outline_rounded,color:disabled?p.muted:
            Theme.of(context).brightness==Brightness.dark?const Color(0xFFFCA5A5):const Color(0xFF991B1B),size:21)),
      ]),
      if(item.type=='attendance_open')Padding(padding:const EdgeInsets.only(top:10),
        child:Text((scan?'inboxScanHint':'inboxRoundClosed').tr,style:TextStyle(color:p.muted,fontSize:13))),
      if(actionable||!item.read)...[
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:6,children:[
          if(actionable)FilledButton(onPressed:disabled?null:()=>_open(item),
            style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
            child:Text((scan?'dashboardScan':item.type=='lesson_reminder'?'attOpen':(item.type=='schedule_reminder'||item.lessonChange)?'inboxViewTimetable':'inboxView').tr)),
          if(!item.read)OutlinedButton(onPressed:disabled?null:()=>_open(item,markOnly:true),
            style:OutlinedButton.styleFrom(foregroundColor:p.accent,side:BorderSide(color:p.accent),
              textStyle:const TextStyle(fontFamily:V2Design.fontFamily,fontWeight:FontWeight.w700)),
            child:Text('inboxRead'.tr)),
        ]),
      ],
    ]));
  }
}
