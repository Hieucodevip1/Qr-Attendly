import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/SchoolSchedulePanel.dart';
import 'package:qr_attendly/views/shared/AttendanceRecordsPage.dart';

DateTime _monday(DateTime d)=>DateTime.utc(d.year,d.month,d.day).subtract(Duration(days:d.weekday-1));
DateTime _vn(DateTime d)=>d.toUtc().add(const Duration(hours:7));
String _date(DateTime d)=>DateFormat('yyyy-MM-dd').format(d);
String _short(DateTime d)=>DateFormat('dd/MM/yyyy').format(d);

/// The account-wide view does not change membership or attendance scope.
class TeachingSchedulePage extends StatefulWidget{
  final String uid;
  const TeachingSchedulePage({super.key,required this.uid});
  @override
  State<TeachingSchedulePage> createState()=>_TeachingSchedulePageState();
}
class _TeachingSchedulePageState extends State<TeachingSchedulePage>{
  DateTime _week=_monday(_vn(DateTime.now()));
  String _filter='';
  int _generation=0;
  bool _loading=true,_failed=false;
  Map<String,dynamic>? _result;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    final token=++_generation,week=_date(_week);
    setState((){_loading=true;_failed=false;_result=null;});
    QrApiClient? client;
    try{
      client=attendanceClient(widget.uid);
      final result=await client.teachingSchedule(weekStart:week);
      requireAttendanceAccount(widget.uid);
      if(mounted&&token==_generation)setState((){
        _result=result;
        if(!(result['schools'] as List).any((s)=>s['key']==_filter))_filter='';
      });
    }catch(_){if(mounted&&token==_generation)setState(()=>_failed=true);}
    finally{client?.close();if(mounted&&token==_generation)setState(()=>_loading=false);}
  }
  void _move(DateTime d){
    final selected=_monday(d);
    if(selected.year<2000||selected.year>2099)return;
    setState(()=>_week=selected);
    _load();
  }
  Future<void> _pick()async{
    final selected=await showDatePicker(context:context,initialDate:DateTime(_week.year,_week.month,_week.day),
      firstDate:DateTime(2000,1,3),lastDate:DateTime(2099,12,31));
    if(mounted&&selected!=null)_move(selected);
  }
  String _school(Map s)=>'${(s['name'] as String? ?? '').isEmpty?'teachingUnnamed'.tr:s['name']} · ${(s['kind']=='independent'?'teachingIndependent':'teachingOfficial').tr}';
  Future<void> _open(Map l)async{
    requireAttendanceAccount(widget.uid);
    final start=DateTime.parse(l['startAt'] as String);
    final offset=_monday(_vn(start)).difference(_monday(_vn(DateTime.now()))).inDays~/7;
    final history=l['scopeKind']=='official'&&offset.abs()>12;
    final page=history?AttendanceLessonRecordsPage(uid:widget.uid,schoolId:l['scopeId'] as String,
      lessonId:l['id'] as String,lessonTitle:l['title'] as String):
      Scaffold(appBar:AppBar(title:Text(l['title'] as String)),
        body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:SchoolSchedulePanel(
          uid:widget.uid,schoolId:l['scopeId'] as String,role:'lecturer',schoolName:l['schoolName'] as String,
          focusLessonId:l['id'] as String,focusStartAt:start))));
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page));
    if(mounted)await _load();
  }
  Widget _lesson(Map l){
    final start=_vn(DateTime.parse(l['startAt'] as String)),end=_vn(DateTime.parse(l['endAt'] as String));
    final cancelled=l['status']=='cancelled',pending=l['status']=='pending_review';
    final conflict=l['conflict']==true||pending;
    final peers=(l['conflictTitles'] as List? ?? []).whereType<String>().toList();
    final palette=Theme.of(context).colorScheme;
    final index=(l['schoolKey'] as String).codeUnits.fold<int>(0,(a,b)=>a+b)%Colors.primaries.length;
    final color=conflict?palette.error:Colors.primaries[index];
    return Card(child:ListTile(
      onTap:pending?null:()=>_open(l),leading:Container(width:5,height:52,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(3))),
      title:Text(l['title'] as String,style:TextStyle(decoration:cancelled?TextDecoration.lineThrough:null,fontWeight:FontWeight.w600)),
      subtitle:Text([
        '${DateFormat('HH:mm').format(start)} – ${DateFormat(start.day==end.day?'HH:mm':'dd/MM HH:mm').format(end)} · ${l['room']}',
        _school({'name':l['schoolName'],'kind':l['scopeKind']}),
        [l['courseCode'],l['sectionCode'],l['academicYear'],l['semester']].where((v)=>v is String&&v.isNotEmpty).join(' · '),
        if(cancelled)'teachingCancelled'.tr,
        if(l['archived']==true)'teachingArchived'.tr,
        if(conflict)peers.isEmpty?'ttConflictGeneric'.tr:'${'ttConflictWith'.tr} ${peers.join(', ')}',
        if(pending)'ttConflictPending'.tr,
      ].where((s)=>s.isNotEmpty).join('\n')),
      trailing:Icon(conflict?Icons.warning_amber_rounded:Icons.chevron_right,color:color),
    ));
  }
  @override
  Widget build(BuildContext context){
    final result=_result;
    final schools=(result?['schools'] as List? ?? []).cast<Map>();
    final lessons=[...(result?['items'] as List? ?? []).cast<Map>(),
      ...(result?['reviewItems'] as List? ?? []).whereType<Map>().where((l)=>l['status']=='pending_review')]
      .where((l)=>_filter.isEmpty||l['schoolKey']==_filter).toList()
      ..sort((a,b)=>(a['startAt'] as String).compareTo(b['startAt'] as String));
    final days=<String,List<Map>>{};
    for(final l in lessons){
      final day=_short(_vn(DateTime.parse(l['startAt'] as String)));
      days.putIfAbsent(day,()=>[]).add(l);
    }
    return Scaffold(appBar:AppBar(title:Text('teachingScheduleTitle'.tr),actions:[
      IconButton(onPressed:_loading?null:_load,tooltip:'teachingRefresh'.tr,icon:const Icon(Icons.refresh)),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:840),
      child:ListView(padding:const EdgeInsets.all(16),children:[
        Row(children:[
          IconButton(onPressed:()=>_move(_week.subtract(const Duration(days:7))),icon:const Icon(Icons.chevron_left)),
          Expanded(child:TextButton.icon(onPressed:_pick,icon:const Icon(Icons.calendar_month_outlined),
            label:Text('${_short(_week)} – ${_short(_week.add(const Duration(days:6)))}',textAlign:TextAlign.center))),
          IconButton(onPressed:()=>_move(_week.add(const Duration(days:7))),icon:const Icon(Icons.chevron_right)),
        ]),
        Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
          Text('smartAllTimesVietnam'.tr,style:Theme.of(context).textTheme.bodySmall),
          TextButton(onPressed:()=>_move(_monday(_vn(DateTime.now()))),child:Text('teachingThisWeek'.tr)),
        ]),
        if(_loading)const LinearProgressIndicator(),
        if(_failed)Text('teachingLoadError'.tr,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(result!=null)...[
          DropdownButtonFormField<String>(value:_filter,isExpanded:true,decoration:InputDecoration(labelText:'teachingFilter'.tr,border:const OutlineInputBorder()),
            items:[DropdownMenuItem(value:'',child:Text('teachingAllSchools'.tr)),
              for(final s in schools)DropdownMenuItem(value:s['key'] as String,child:Text(_school(s),overflow:TextOverflow.ellipsis))],
            onChanged:(v)=>setState(()=>_filter=v??'')),
          if(result['partial']==true)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('teachingPartial'.tr)),
          if((result['conflictCount'] as int? ?? 0)>0)Padding(padding:const EdgeInsets.symmetric(vertical:10),
            child:Text('teachingConflictCount'.trParams({'count':'${result['conflictCount']}'}),style:TextStyle(color:Theme.of(context).colorScheme.error))),
          if(lessons.isEmpty)Padding(padding:const EdgeInsets.all(20),child:Text('teachingNoLessons'.tr,textAlign:TextAlign.center)),
          for(final day in days.entries)...[
            Padding(padding:const EdgeInsets.only(top:18,bottom:6),child:Text(day.key,style:Theme.of(context).textTheme.titleMedium)),
            for(final l in day.value)_lesson(l),
          ]
        ],
      ])))));
  }
}
