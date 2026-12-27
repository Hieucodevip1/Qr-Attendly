import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/NotificationSwitchTheme.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

/// A reminder settings failure never hides the timetable or blocks attendance.
class LessonReminderTile extends StatefulWidget {
  final String lessonId;
  final SchoolInboxService service;
  const LessonReminderTile({super.key,required this.lessonId,required this.service});
  @override
  State<LessonReminderTile> createState()=>_LessonReminderTileState();
}

class _LessonReminderTileState extends State<LessonReminderTile>{
  LessonReminderSettings? _data;
  bool _busy=true,_error=false;
  @override
  void initState(){
    super.initState();
    _load();
  }
  Future<void> _load({bool? enabled})async{
    setState((){_busy=true;_error=false;});
    try{
      final result=await widget.service.lessonSettings(widget.lessonId,enabled:enabled);
      if(mounted)setState(()=>_data=result);
    }catch(_){
      if(mounted)setState((){_error=true;_data=null;});
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),data=_data;
    return Theme(data:notificationSwitchTheme(context),child:Material(color:p.panel,shape:RoundedRectangleBorder(
      borderRadius:BorderRadius.circular(18),side:BorderSide(color:p.border)),
      clipBehavior:Clip.antiAlias,
      child:Padding(padding:const EdgeInsets.all(8),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(data!=null)SwitchListTile(
            key:const Key('lesson-reminder-switch'),
            title:Text((data.classScoped?'inboxClassReminders':'inboxOccurrenceReminders').tr,
              style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
            subtitle:Text(!data.schoolRemindersEnabled?'inboxReminderSchoolOff'.tr:
              !data.remindersEnabled?'inboxReminderMasterOff'.tr:
              data.classScoped?'inboxClassEffective'.trArgs([data.reminderMinutes.toString()]):
              'inboxOccurrenceHint'.trArgs([data.reminderMinutes.toString()]),style:TextStyle(color:p.muted)),
            value:data.classEnabled,
            onChanged:_busy||!data.schoolRemindersEnabled||!data.remindersEnabled?null:(v)=>_load(enabled:v)),
          if(_busy)const Padding(padding:EdgeInsets.all(8),child:LinearProgressIndicator()),
          if(_error)Padding(padding:const EdgeInsets.all(8),child:Column(children:[
            Text('inboxError'.tr,style:TextStyle(color:p.muted)),
            TextButton(onPressed:()=>_load(),child:Text('workspaceRefresh'.tr)),
          ])),
        ],
      )),
    ));
  }
}
