import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String _changeError(Object e){
  if(e is QrApiException){
    const known={'INVALID_LESSON_CHANGE','LESSON_CHANGED','LESSON_ENDED','ATTENDANCE_EXISTS',
      'MAKEUP_NOT_AVAILABLE','INVALID_MAKEUP_TIME','TIMETABLE_CONFLICT','SOURCE_LOCKED',
      'LESSON_UNAVAILABLE','NOT_ASSIGNED','MEMBERSHIP_REQUIRED','SCHOOL_ADMIN_REQUIRED',
      'IMPORT_WINDOW_TOO_LARGE','TEACHING_CONFLICT','TEACHING_SCOPE_UNAVAILABLE'};
    if(known.contains(e.code))return ('lessonChangeErr_'+e.code).tr;
  }
  return 'lessonChangeError'.tr;
}

/// A confirmed lecturer action immediately takes effect on the server. No
/// client-supplied roster, actor, end time or approval status is accepted.
class LessonChangePage extends StatefulWidget {
  final String uid,schoolId,timeZone;
  final ApiScheduleSession session;
  final bool makeup;
  const LessonChangePage({super.key,required this.uid,required this.schoolId,
    required this.timeZone,required this.session,required this.makeup});
  @override
  State<LessonChangePage> createState()=>_LessonChangePageState();
}
class _LessonChangePageState extends State<LessonChangePage>{
  final reason=TextEditingController();
  late final room=TextEditingController(text:widget.session.room);
  final form=GlobalKey<FormState>();
  tz.Location? zone;
  DateTime? day;
  TimeOfDay? time;
  bool busy=false;
  String? error;
  Duration get duration=>widget.session.endAt.difference(widget.session.startAt);
  tz.TZDateTime? get start{
    final z=zone,d=day,t=time;
    if(z==null||d==null||t==null)return null;
    final value=tz.TZDateTime(z,d.year,d.month,d.day,t.hour,t.minute);
    // Do not silently shift a nonexistent local time at a DST boundary.
    if(value.year!=d.year||value.month!=d.month||value.day!=d.day||value.hour!=t.hour||value.minute!=t.minute)return null;
    return value;
  }
  @override
  void initState(){
    super.initState();
    if(widget.makeup){
      try{tzdata.initializeTimeZones();zone=tz.getLocation(widget.timeZone);}catch(_){}
      final z=zone;
      if(z!=null){
        final local=tz.TZDateTime.now(z),old=tz.TZDateTime.from(widget.session.endAt,z);
        final base=old.isAfter(local)?old:local;
        final next=DateTime(base.year,base.month,base.day+1);
        final previous=tz.TZDateTime.from(widget.session.startAt,z);
        day=next;time=TimeOfDay(hour:previous.hour,minute:previous.minute);
      }
    }
  }
  @override
  void dispose(){reason.dispose();room.dispose();super.dispose();}
  Future<void> pickDay()async{
    final z=zone;
    if(z==null)return;
    final now=tz.TZDateTime.now(z),today=DateTime(now.year,now.month,now.day);
    final last=today.add(const Duration(days:84));
    final initial=day==null||day!.isBefore(today)||day!.isAfter(last)?today:day!;
    final picked=await showDatePicker(context:context,initialDate:initial,firstDate:today,lastDate:last);
    if(mounted&&picked!=null)setState(()=>day=picked);
  }
  Future<void> pickTime()async{
    final picked=await showTimePicker(context:context,initialTime:time??const TimeOfDay(hour:8,minute:0));
    if(mounted&&picked!=null)setState(()=>time=picked);
  }
  Future<void> submit()async{
    if(busy||form.currentState?.validate()!=true)return;
    final target=start;
    if(widget.makeup&&(target==null||!target.isAfter(DateTime.now())||
      target.isBefore(widget.session.endAt))){
      setState(()=>error='lessonChangeErr_INVALID_MAKEUP_TIME'.tr);return;
    }
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text((widget.makeup?'lessonMakeup':'lessonCancel').tr),
      content:Text((widget.makeup?'lessonMakeupConfirm':'lessonCancelConfirm').tr),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('lessonChangeConfirm'.tr))]));
    if(!mounted||ok!=true||busy)return;
    setState((){busy=true;error=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      client=attendanceClient(widget.uid);
      final result=await client.lessonChange(schoolId:widget.schoolId,action:widget.makeup?'makeup':'cancel',
        data:{'lessonId':widget.session.id,'reason':reason.text.trim(),
          if(widget.makeup)'startAt':target!.toUtc().toIso8601String(),
          if(widget.makeup)'room':room.text.trim()});
      requireAttendanceAccount(widget.uid);
      if(widget.makeup?result['makeupOf']!=widget.session.id:
        result['lessonId']!=widget.session.id||result['status']!='cancelled')
        throw const FormatException('Invalid lesson change receipt.');
      if(mounted){
        setState(()=>busy=false);
        Navigator.of(context).pop(true);
      }
    }catch(e){if(mounted)setState(()=>error=_changeError(e));}
    finally{client?.close();if(mounted&&busy)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final target=start;
    final format=DateFormat('dd/MM/yyyy HH:mm');
    final title=(widget.makeup?'lessonMakeup':'lessonCancel').tr;
    return PopScope(canPop:!busy,child:Scaffold(
      appBar:AppBar(title:Text(title)),
      body:Form(key:form,child:WorkspaceDetailList(maxWidth:620,children:[
        WorkspaceScopeHeader(icon:widget.makeup?Icons.event_available_outlined:Icons.event_busy_outlined,
          title:widget.session.title,scope:[widget.session.sectionCode,widget.session.room].where((v)=>v.isNotEmpty).join(' · ')),
        const SizedBox(height:12),
        V2Notice(message:(widget.makeup?'lessonMakeupInfo':'lessonCancelInfo').tr,
          tone:widget.makeup?V2NoticeTone.info:V2NoticeTone.warning),
        const SizedBox(height:16),
        if(widget.makeup)V2Section(title:'lessonMakeup'.tr,children:[
          Text('${'ttSchoolTime'.tr}: ${widget.timeZone}',style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:8),
          OutlinedButton.icon(key:const Key('v2-makeup-date'),onPressed:busy||zone==null?null:pickDay,icon:const Icon(Icons.calendar_today_outlined),
            label:Text(day==null?'lessonChangeDate'.tr:DateFormat('dd/MM/yyyy').format(day!))),
          const SizedBox(height:8),
          OutlinedButton.icon(key:const Key('v2-makeup-time'),onPressed:busy||zone==null?null:pickTime,icon:const Icon(Icons.schedule),
            label:Text(time==null?'lessonChangeStart'.tr:time!.format(context))),
          if(target!=null)V2InformationRow(label:'ttTime'.tr,value:'${format.format(target)} – ${format.format(target.add(duration))}'),
          const SizedBox(height:10),
          TextFormField(controller:room,enabled:!busy,maxLength:120,
            decoration:InputDecoration(labelText:'ttRoom'.tr),
            validator:(v)=>v==null||v.trim().isEmpty?'lessonChangeRequired'.tr:null),
        ]),
        V2Section(title:'lessonChangeReason'.tr,children:[
          TextFormField(controller:reason,enabled:!busy,maxLength:300,minLines:3,maxLines:5,
            decoration:InputDecoration(labelText:'lessonChangeReason'.tr),
            validator:(v)=>v==null||v.trim().length<3?'lessonChangeRequired'.tr:null),
          Text('lessonChangeSharedReason'.tr,style:Theme.of(context).textTheme.bodySmall),
        ]),
        if(widget.makeup&&zone==null)V2Notice(message:'lessonChangeZoneError'.tr,tone:V2NoticeTone.danger),
        if(error!=null)V2Notice(message:error!,tone:V2NoticeTone.danger),
        if(busy)const LinearProgressIndicator(),
        FilledButton.icon(key:const Key('v2-lesson-change-submit'),
          onPressed:busy||(widget.makeup&&zone==null)?null:submit,
          icon:Icon(widget.makeup?Icons.event_available:Icons.event_busy),
          label:Text('lessonChangeConfirm'.tr)),
      ]))));
  }
}

/// Read-only, paginated audit trail; no delete or approve action is exposed.
class LessonChangeAuditPage extends StatefulWidget{
  final String uid,schoolId,schoolName;
  const LessonChangeAuditPage({super.key,required this.uid,required this.schoolId,required this.schoolName});
  @override
  State<LessonChangeAuditPage> createState()=>_LessonChangeAuditPageState();
}
class _LessonChangeAuditPageState extends State<LessonChangeAuditPage>{
  final rows=<Map<String,dynamic>>[];
  String? cursor,error;
  String filter='all';
  bool busy=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load({bool more=false})async{
    if(busy||more&&cursor==null)return;
    setState((){busy=true;error=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      client=attendanceClient(widget.uid);
      final result=await client.lessonChange(schoolId:widget.schoolId,action:'audit',
        data:{if(more)'cursor':cursor!});
      requireAttendanceAccount(widget.uid);
      final raw=result['items'],next=result['nextCursor'];
      if(raw is! List||raw.length>50||raw.any((r)=>r is! Map<String,dynamic>)||
        (next!=null&&(next is! String||!RegExp(r'^[a-f0-9]{32}$').hasMatch(next))))
        throw const FormatException('Invalid audit response.');
      if(!mounted)return;
      setState((){if(!more)rows.clear();rows.addAll(raw.cast<Map<String,dynamic>>());cursor=next as String?;});
    }catch(e){if(mounted)setState((){rows.clear();cursor=null;error=_changeError(e);});}
    finally{client?.close();if(mounted)setState(()=>busy=false);}
  }
  String timestamp(Object? value){
    final date=DateTime.tryParse(value?.toString()??'');
    return date==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('lessonChangeAudit'.tr),
      actions:[IconButton(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr)]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
        child:ListView(padding:const EdgeInsets.all(20),children:[
          Text(widget.schoolName,style:TextStyle(color:p.accent,fontWeight:FontWeight.w700)),
          Text('apiScheduleDeviceTime'.tr,style:TextStyle(color:p.muted)),
          const SizedBox(height:12),
          V2Tabs(tabs:[
            for(final action in ['all','cancel','makeup'])V2Tab(
              label:action=='all'?(Get.locale?.languageCode=='vi'?'Tất cả':'All'):
                (action=='makeup'?'lessonMakeup':'lessonCancelled').tr,
              selected:filter==action,onTap:busy?null:()=>setState(()=>filter=action)),
          ]),
          if(busy)const LinearProgressIndicator(),
          if(error!=null)V2Notice(message:error!,tone:V2NoticeTone.danger),
          if(rows.isEmpty&&!busy&&error==null)V2DataState(icon:Icons.history,title:'lessonChangeAuditEmpty'.tr),
          if(rows.isNotEmpty&&!rows.any((r)=>filter=='all'||r['action']==filter))
            Text(Get.locale?.languageCode=='vi'?'Không có nhật ký phù hợp trong dữ liệu đã tải.':'No matching entries in loaded data.'),
          for(final row in rows)if(row['lesson'] is Map&&(filter=='all'||row['action']==filter))V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text((row['action']=='makeup'?'lessonMakeup':'lessonCancelled').tr,
                style:TextStyle(color:p.accent,fontWeight:FontWeight.w800)),
              Text(row['lesson']['title']?.toString()??''),
              if((row['lesson']['sectionCode']?.toString()??'').isNotEmpty)Text(row['lesson']['sectionCode'].toString()),
              Text('${timestamp(row['lesson']['startAt'])} – ${timestamp(row['lesson']['endAt'])}'),
              Text('${'ttRoom'.tr}: ${row['lesson']['room']??''}'),
              if(row['originalLesson'] is Map)Text('${'lessonChangeOriginal'.tr}: ${timestamp(row['originalLesson']['startAt'])}'),
              Text('${'lessonChangeReason'.tr}: ${row['reason']??''}'),
              SelectableText('${'lessonChangeActor'.tr}: ${(row['actorName']?.toString()??'').isEmpty?'':row['actorName'].toString()+' · '}${row['actorUid']??''}'),
              Text(timestamp(row['createdAt']),style:TextStyle(color:p.muted)),
            ])),
          if(cursor!=null)TextButton(onPressed:busy?null:()=>load(more:true),child:Text('lessonChangeMore'.tr)),
        ])))));
  }
}
