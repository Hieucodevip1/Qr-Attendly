import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;

class SchoolDayLesson {
  final String id,title,course,section,room,start,end,status;
  final int? studentCount;
  const SchoolDayLesson({required this.id,required this.title,required this.course,
    required this.section,required this.room,required this.start,required this.end,
    required this.status,required this.studentCount});
  static const statuses=['open','closed','not_open','needs_review','cancelled'];
  factory SchoolDayLesson.fromJson(Map<String,dynamic> json){
    String string(String key){
      final value=json[key];
      if(value is! String)throw const FormatException('Invalid school day.');
      return value;
    }
    final status=string('status'),id=string('lessonId'),count=json['studentCount'];
    if(!statuses.contains(status)||!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$').hasMatch(id)||
      count!=null&&(count is! int||count<0||count>120))throw const FormatException('Invalid lesson.');
    return SchoolDayLesson(id:id,title:string('title'),course:string('courseCode'),
      section:string('sectionCode'),room:string('room'),start:string('startTime'),
      end:string('endTime'),status:status,studentCount:count as int?);
  }
}

String _status(String value)=>switch(value){
  'open'=>_t('Đang mở','Open'),
  'closed'=>_t('Đã đóng','Closed'),
  'not_open'=>_t('Chưa mở','Not opened'),
  'needs_review'=>_t('Cần rà soát','Needs review'),
  'cancelled'=>_t('Đã báo nghỉ','Cancelled'),
  _=>_t('Tất cả','All'),
};
WorkspaceTone _tone(String status)=>switch(status){
  'open'=>WorkspaceTone.blue,'closed'=>WorkspaceTone.green,
  'needs_review'=>WorkspaceTone.amber,'cancelled'=>WorkspaceTone.red,_=>WorkspaceTone.neutral,
};
IconData _icon(String status)=>switch(status){
  'open'=>Icons.qr_code_2_rounded,'closed'=>Icons.check_circle_outline,
  'needs_review'=>Icons.warning_amber_rounded,'cancelled'=>Icons.event_busy_outlined,
  _=>Icons.schedule_outlined,
};

/// Status counts are explicitly limited to the loaded, authorized school day.
List<WorkspaceMetric> schoolDayMetrics(List<SchoolDayLesson> lessons,{required bool loaded})=>[
  for(final status in SchoolDayLesson.statuses.take(4))
    WorkspaceMetric(label:_status(status), value:loaded?'${lessons.where((l)=>l.status==status).length}':'—',
      icon:_icon(status),tone:_tone(status)),
];

class SchoolDayLessonCard extends StatelessWidget {
  final SchoolDayLesson lesson;
  final int? confirmed;
  final bool loading;
  final VoidCallback? onLoad;
  const SchoolDayLessonCard({super.key,required this.lesson,this.confirmed,this.loading=false,this.onLoad});
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),color=workspaceToneColor(context,_tone(lesson.status));
    final metadata=[lesson.course,lesson.section].where((s)=>s.isNotEmpty).join(' · ');
    final place=[if(lesson.start.isNotEmpty)lesson.end.isEmpty?lesson.start:'${lesson.start} – ${lesson.end}',
      lesson.room].where((s)=>s.isNotEmpty).join(' · ');
    return Container(
      padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:p.panel,border:Border.all(color:p.border),
        borderRadius:BorderRadius.circular(18)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Container(width:42,height:42,decoration:BoxDecoration(color:p.accentSoft,borderRadius:BorderRadius.circular(12)),
            child:Icon(_icon(lesson.status),color:p.accent)),
          const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(lesson.title.isEmpty?_t('Buổi học chưa có tên','Unnamed lesson'):lesson.title,
              style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:15)),
            if(metadata.isNotEmpty)Text(metadata,style:TextStyle(color:p.muted,fontSize:12)),
            Text(place,style:TextStyle(color:p.muted,fontSize:12)),
          ])),
        ]),
        const SizedBox(height:8),
        Align(alignment:Alignment.centerLeft,child:Container(
          padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
          decoration:BoxDecoration(color:color.withValues(alpha:.1),borderRadius:BorderRadius.circular(20)),
          child:Text(_status(lesson.status),style:TextStyle(color:color,fontWeight:FontWeight.w700,fontSize:12)))),
        const Divider(height:24),
        Row(children:[
          Expanded(child:Text(_t('Có mặt / sĩ số','Present or late / enrolled'),style:TextStyle(color:p.muted))),
          Text('${confirmed??'—'} / ${lesson.studentCount??'—'}',
            style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:17)),
        ]),
        if(loading)const Padding(padding:EdgeInsets.only(top:8),child:LinearProgressIndicator()),
        if(lesson.status!='cancelled'&&lesson.status!='needs_review')
          Align(alignment:Alignment.centerRight,child:TextButton.icon(
            key:ValueKey('v2-school-count-${lesson.id}'),onPressed:onLoad,
            icon:Icon(confirmed==null?Icons.bar_chart_rounded:Icons.refresh_rounded),
            label:Text(confirmed==null?_t('Xem số liệu','View counts'):_t('Cập nhật số liệu','Refresh counts')))),
      ]),
    );
  }
}

class SchoolAttendanceMonitorPage extends StatefulWidget {
  final String uid,schoolId,schoolName;
  final bool embedded,scheduleMode;
  final VoidCallback? onReports;
  const SchoolAttendanceMonitorPage({super.key,required this.uid,required this.schoolId,
    required this.schoolName,this.embedded=false,this.scheduleMode=false,this.onReports});
  @override State<SchoolAttendanceMonitorPage> createState()=>_SchoolAttendanceMonitorPageState();
}
class _SchoolAttendanceMonitorPageState extends State<SchoolAttendanceMonitorPage>{
  List<SchoolDayLesson> _lessons=[];
  Map<String,int> _confirmed={};
  String? _cursor,_day,_zone,_version,_source,_error,_detail,_today,_requestedDate;
  String _filter='all';
  bool _busy=false;
  bool get _waiting=>_busy||_detail!=null;
  @override void initState(){super.initState();_load();}
  Future<Map<String,dynamic>> _call(String action,Map<String,dynamic> data)async{
    requireAttendanceAccount(widget.uid);
    final c=attendanceClient(widget.uid);
    try{
      final result=await c.attendanceAnalytics(schoolId:widget.schoolId,role:'school_admin',action:action,data:data);
      requireAttendanceAccount(widget.uid);
      return result;
    }finally{c.close();}
  }
  void _clear(){_lessons=[];_confirmed={};_cursor=null;_day=null;_zone=null;_version=null;_source=null;}
  Future<void> _load({bool more=false})async{
    if(_waiting||more&&_cursor==null)return;
    setState((){_busy=true;_error=null;if(!more)_clear();});
    try{
      final r=await _call('school-day',{if(more)...{'cursor':_cursor,'day':_day,'version':_version},
        if(_requestedDate!=null)'date':_requestedDate});
      final day=r['day'],today=r['today'],zone=r['timeZone'],version=r['version'],source=r['source'];
      final raw=r['lessons'],next=r['nextCursor'];
      if(day is! String||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)||
        today is! String||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(today)||
        zone is! String||version is! String||source is! String||raw is! List||raw.length>15||
        (next!=null&&next is! String)||(more&&(day!=_day||version!=_version||zone!=_zone||source!=_source||next==_cursor))){
        throw const FormatException('Invalid school day.');
      }
      final rows=raw.map((v)=>SchoolDayLesson.fromJson(Map<String,dynamic>.from(v as Map))).toList();
      final ids={for(final row in _lessons)row.id};
      if(rows.any((row)=>!ids.add(row.id)))throw const FormatException('Duplicate lesson.');
      if(!mounted)return;
      setState((){_day=day;_today=today;_zone=zone;_version=version;_source=source;_cursor=next as String?;_lessons.addAll(rows);});
    }catch(_){
      if(mounted)setState((){_clear();_requestedDate=null;_error=_t('Không tải được dữ liệu. Hãy làm mới hoặc kiểm tra quyền truy cập.',
        'Could not load data. Refresh or check your access.');});
    }finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _loadCounts(SchoolDayLesson lesson)async{
    if(_waiting||_day==null||_version==null)return;
    setState((){_detail=lesson.id;_confirmed.remove(lesson.id);_error=null;});
    try{
      final result=await _call('school-day-detail',{'lessonId':lesson.id,'day':_day,'version':_version});
      final counts=result['counts'],total=result['studentCount'];
      const keys=['present','late','absent','excused','pending','unrecorded'];
      if(result['lessonId']!=lesson.id||result['day']!=_day||result['version']!=_version||
        total!=lesson.studentCount||counts is! Map||
        keys.any((k)=>counts[k] is! int||(counts[k] as int)<0)||
        keys.fold(0,(sum,k)=>sum+(counts[k] as int))!=total)throw const FormatException('Invalid lesson counts.');
      if(mounted)setState(()=>_confirmed[lesson.id]=(counts['present'] as int)+(counts['late'] as int));
    }catch(e){
      if(mounted)setState((){
        if(e is! QrApiException||!['TOO_MANY_ROUNDS','LESSON_UNAVAILABLE'].contains(e.code))_clear();
        _error=_t('Không tải được số liệu buổi học. Hãy làm mới.', 'Could not load lesson counts. Refresh.');
      });
    }finally{if(mounted)setState(()=>_detail=null);}
  }
  Future<void> _selectDate()async{
    if(_waiting||_today==null||_day==null)return;
    final today=DateTime.parse(_today!),selected=DateTime.parse(_day!);
    final date=await showDatePicker(context:context,initialDate:selected,
      firstDate:DateTime(today.year,today.month,today.day-366),
      lastDate:DateTime(today.year,today.month,today.day+366));
    if(!mounted||date==null)return;
    _requestedDate=date.toIso8601String().substring(0,10);
    await _load();
  }
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final visible=_lessons.where((l)=>_filter=='all'||l.status==_filter).toList();
    final ready=_day!=null&&_source!='unconfigured';
    final body=WorkspaceDetailList(children:[
      Row(children:[
        Expanded(child:Text(widget.scheduleMode?_t('Lịch học toàn trường','School timetable'):_t('Điểm danh toàn trường','School attendance'),
          style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:23))),
        IconButton(onPressed:_waiting?null:()=>_load(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
      ]),
      Text(widget.schoolName,style:TextStyle(color:p.muted)),
      if(_day!=null)Text('$_day · $_zone',style:TextStyle(color:p.muted,fontSize:12)),
      if(widget.scheduleMode)OutlinedButton.icon(onPressed:_waiting||_today==null||_day==null?null:_selectDate,
        icon:const Icon(Icons.calendar_month_outlined),label:Text(_t('Chọn ngày','Select date'))),
      const SizedBox(height:16),
      WorkspaceMetricGrid(metrics:schoolDayMetrics(_lessons,loaded:ready)),
      const SizedBox(height:6),
      if(ready)Text(_cursor!=null?_t('Số liệu tại thời điểm tải của ${_lessons.length} buổi.','Snapshots for ${_lessons.length} loaded lessons.'):
        _t('Đã tải tất cả ${_lessons.length} buổi trong ngày đã chọn.','All ${_lessons.length} lessons on the selected day loaded.'),
        style:TextStyle(color:p.muted,fontSize:12)),
      const SizedBox(height:12),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),
        child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(_source=='unconfigured')Text('dashboardRecordsUnavailable'.tr),
      if(ready)...[
        Wrap(spacing:6,runSpacing:4,children:[
          for(final status in ['all',...SchoolDayLesson.statuses])FilterChip(
            label:Text(_status(status)),selected:_filter==status,
            onSelected:(value)=>setState(()=>_filter=value?status:'all')),
        ]),
        const SizedBox(height:14),
        if(visible.isEmpty&&!_busy)Text(_t('Không có buổi học phù hợp trong dữ liệu đã tải.',
          'No matching lessons in the loaded data.'),style:TextStyle(color:p.muted)),
        for(final lesson in visible)Padding(padding:const EdgeInsets.only(bottom:10),
          child:SchoolDayLessonCard(lesson:lesson,confirmed:_confirmed[lesson.id],loading:_detail==lesson.id,
            onLoad:_waiting?null:()=>_loadCounts(lesson))),
        if(_cursor!=null)OutlinedButton.icon(onPressed:_waiting?null:()=>_load(more:true),
          icon:const Icon(Icons.expand_more),label:Text('accountLoadMore'.tr)),
      ],
      if(widget.onReports!=null)OutlinedButton.icon(onPressed:widget.onReports,
        icon:const Icon(Icons.bar_chart_rounded),label:Text(_t('Báo cáo chuyên cần','Attendance reports'))),
    ]);
    return widget.embedded?body:Scaffold(backgroundColor:p.background,
      appBar:AppBar(title:Text(widget.scheduleMode?_t('Lịch học','Timetable'):_t('Điểm danh','Attendance'))),body:body);
  }
}
