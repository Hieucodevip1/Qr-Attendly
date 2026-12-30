import 'package:qr_attendly/services/WorkspaceRefresh.dart';
import 'package:qr_attendly/models/IndependentTerm.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:qr_attendly/models/AttendanceRecord.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/LeaveRequestsPage.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart' show attendanceMetrics;
import 'package:qr_attendly/views/shared/AttendanceV2Components.dart' show attendanceUiText;

String _status(String value)=>('recStatus_'+value).tr;
String _error(Object e) {
  if(e is QrApiException && ['RECORD_CHANGED','CORRECTION_TOO_EARLY','TOO_MANY_ROUNDS'].contains(e.code)){
    return ('recErr_'+e.code).tr;
  }
  return attendanceError(e);
}
bool _zonesReady=false;
String _date(DateTime value,String zone) {
  if(!_zonesReady){tzdata.initializeTimeZones();_zonesReady=true;}
  try{return DateFormat('dd/MM HH:mm').format(tz.TZDateTime.from(value,tz.getLocation(zone)));}
  catch(_){return DateFormat('dd/MM HH:mm').format(value.toUtc());}
}
Widget _panel(AuthPalette p,Widget child)=>Container(
  padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:p.panel,
    border:Border.all(color:p.border),borderRadius:BorderRadius.circular(18)),child:child);
Widget _chip(String status) => Builder(builder:(context){
  final tone=switch(status){
    'present'=>WorkspaceTone.green,'late'=>WorkspaceTone.amber,
    'absent'=>WorkspaceTone.red,'excused'=>WorkspaceTone.blue,
    _=>WorkspaceTone.neutral,
  };
  final color=workspaceToneColor(context,tone);
  return Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
    decoration:BoxDecoration(color:color.withValues(alpha:.12),borderRadius:BorderRadius.circular(12)),
    child:Text(_status(status),style:TextStyle(color:color,fontWeight:FontWeight.w700,fontSize:12)));
});
Widget _counts(AuthPalette p,Map<String,int> counts)=>Wrap(spacing:9,runSpacing:9,children:[
  for(final status in AttendanceRecord.statuses)
    Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:9),
      decoration:BoxDecoration(color:p.field,borderRadius:BorderRadius.circular(12)),
      child:Text('${_status(status)}: ${counts[status]}',style:TextStyle(
        color:p.ink,fontSize:12,fontWeight:FontWeight.w600))),
]);
Future<Map<String,dynamic>> _request(String uid,String schoolId,String action,Map<String,dynamic> body)async{
  requireAttendanceAccount(uid);
  final client=attendanceClient(uid);
  try{
    final result=await client.attendance(schoolId:schoolId,action:action,data:body);
    requireAttendanceAccount(uid);
    return result;
  }finally{client.close();}
}
Widget _summary(AuthPalette p,AttendanceWeek data) {
  final student=data.role=='student',counts=data.counts,rate=attendanceRate(counts);
  final total=counts['present']!+counts['late']!+counts['absent']!;
  return Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(
    color:p.button,borderRadius:BorderRadius.circular(22)),child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text((student?'recWeekRate':'recWeekLessons').tr,style:const TextStyle(color:Colors.white)),
      const SizedBox(height:8),
      Text(student?(rate==null?'—':'$rate%'):'${data.lessons.length}',
        style:const TextStyle(color:Colors.white,fontSize:38,fontWeight:FontWeight.w800)),
      const SizedBox(height:8),
      if(student&&rate!=null) ...[
        LinearProgressIndicator(value:rate/100,color:Colors.white,backgroundColor:Colors.white30),
        const SizedBox(height:8),
        Text('${counts['present']!+counts['late']!}/$total ${'recCountedLessons'.tr}',
          style:const TextStyle(color:Colors.white)),
      ] else Text((student?'recNoCounted':'recOpenLesson').tr,style:const TextStyle(color:Colors.white70)),
      if(data.truncated) Text('ttTruncated'.tr,style:const TextStyle(color:Colors.white70)),
    ]));
}

class AttendanceRecordsPanel extends StatefulWidget {
  final String uid,schoolId,role;
  final bool summaryOnly;
  final WorkspaceRefresh? refresh;
  final IndependentTerm? independentTerm;
  const AttendanceRecordsPanel({super.key,required this.uid,required this.schoolId,
    required this.role,this.summaryOnly=false,this.independentTerm,this.refresh});
  @override
  State<AttendanceRecordsPanel> createState()=>_AttendanceRecordsPanelState();
}
class _AttendanceRecordsPanelState extends State<AttendanceRecordsPanel>{
  late int _offset=widget.independentTerm?.currentWeek??0;
  late Future<AttendanceWeek> _future;
  AttendanceWeek? _lastData;
  bool _loading=false;
  int _generation=0;
  @override
  void initState(){
    super.initState();widget.refresh?.add(_refresh);_future=_load();
  }
  @override
  void dispose(){widget.refresh?.remove(_refresh);_generation++;super.dispose();}
  Future<AttendanceWeek> _load()async{
    final generation=++_generation,uid=widget.uid,schoolId=widget.schoolId,role=widget.role,offset=_offset;
    _loading=true;
    try{
      final raw=await _request(uid,schoolId,'records-week',{'role':role,'weekOffset':offset});
      final data=AttendanceWeek.fromJson(raw,schoolId:schoolId,role:role);
      if(mounted&&generation==_generation)_lastData=data;
      return data;
    }catch(e){
      if(generation==_generation&&workspaceAccessDenied(e))_lastData=null;
      rethrow;
    }finally{if(generation==_generation)_loading=false;}
  }
  Future<void> _refresh()async{
    if(!mounted)return;
    if(!_loading)setState(()=>_future=_load());
    try{await _future;}catch(_){}
  }
  void _move(int value){
    if(value==_offset){_refresh();return;}
    setState((){_offset=value;_lastData=null;_future=_load();});
  }
  @override
  void didUpdateWidget(covariant AttendanceRecordsPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.refresh!=widget.refresh){oldWidget.refresh?.remove(_refresh);widget.refresh?.add(_refresh);}
    if(oldWidget.uid!=widget.uid||oldWidget.schoolId!=widget.schoolId||oldWidget.role!=widget.role){
      _offset=widget.independentTerm?.currentWeek??0;_lastData=null;_future=_load();
    }
  }
  Future<void> _detail(AttendanceLesson lesson)async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
      AttendanceLessonRecordsPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:lesson.lessonId,
        lessonTitle:lesson.title)));
    if(mounted)_move(_offset);
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return FutureBuilder<AttendanceWeek>(future:_future,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done&&_lastData==null)return _panel(p,const LinearProgressIndicator());
      final stale=snapshot.hasError&&!workspaceAccessDenied(snapshot.error)&&_lastData!=null;
      final data=stale||snapshot.connectionState!=ConnectionState.done?_lastData:snapshot.data;
      if(snapshot.hasError&&!stale||data==null)return _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(_error(snapshot.error??const FormatException()),style:TextStyle(color:p.muted)),
        TextButton(onPressed:()=>_move(_offset),child:Text('workspaceRefresh'.tr)),
      ]));
      if(data.source=='unconfigured')return _panel(p,Text('dashboardRecordsUnavailable'.tr,style:TextStyle(color:p.muted)));
      final student=data.role=='student';
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(stale)_panel(p,Text(Get.locale?.languageCode=='vi'?'Chưa cập nhật được. Đang hiển thị dữ liệu đã tải trước đó.':
          'Could not refresh. Showing previously loaded data.')),
        if(snapshot.connectionState!=ConnectionState.done)const LinearProgressIndicator(),
        if(!widget.summaryOnly) ...[
          if(widget.independentTerm!=null) DropdownButton<int>(value:_offset,isExpanded:true,
            items:List.generate(widget.independentTerm!.weeks,(i)=>DropdownMenuItem(value:i,child:Text('${'ttAcademicWeek'.tr} ${i+1}'))),
            onChanged:(i){if(i!=null)_move(i);}),
          if(data.source=='demo')Padding(padding:const EdgeInsets.only(bottom:10),
            child:Text('apiScheduleDemo'.tr,style:TextStyle(color:p.accent,fontWeight:FontWeight.w700))),
          _panel(p,Row(children:[
            IconButton(onPressed:_offset<=(widget.independentTerm!=null?0:-12)?null:()=>_move(_offset-1),tooltip:'ttPrevious'.tr,icon:const Icon(Icons.chevron_left)),
            Expanded(child:Text('${DateFormat('dd/MM').format(DateTime.parse(data.weekStart))} – ${DateFormat('dd/MM/yyyy').format(DateTime.parse(data.weekEnd).subtract(const Duration(days:1)))}',textAlign:TextAlign.center,
              style:TextStyle(color:p.ink,fontWeight:FontWeight.w700))),
            IconButton(onPressed:_offset>=(widget.independentTerm!=null?widget.independentTerm!.weeks-1:12)?null:()=>_move(_offset+1),tooltip:'ttNext'.tr,icon:const Icon(Icons.chevron_right)),
          ])),const SizedBox(height:12),
        ],
        _summary(p,data),
        if(!widget.summaryOnly) ...[
          const SizedBox(height:12),
          if(student)_panel(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            _counts(p,data.counts),const SizedBox(height:9),
            Text('recRateHint'.tr,style:TextStyle(color:p.muted,fontSize:12)),
          ])),
          if(student)const SizedBox(height:12),
          Text('${'ttSchoolTime'.tr}: ${data.timeZone}',style:TextStyle(color:p.muted,fontSize:12)),
          const SizedBox(height:8),
          if(data.lessons.isEmpty)_panel(p,Text('recEmptyWeek'.tr,style:TextStyle(color:p.muted))),
          for(final lesson in data.lessons)Padding(padding:const EdgeInsets.only(bottom:9),
            child:_panel(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(lesson.title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:16)),
              const SizedBox(height:5),
              Text('${_date(lesson.startAt,data.timeZone)} · ${lesson.room}',style:TextStyle(color:p.muted,fontSize:12)),
              const SizedBox(height:8),
              if(student&&lesson.record!=null)...[
                Wrap(spacing:8,runSpacing:5,crossAxisAlignment:WrapCrossAlignment.center,children:[
                  _chip(lesson.record!.status),
                  if(lesson.record!.method=='manual')Text('recManual'.tr,style:TextStyle(color:p.muted,fontSize:12)),
                  if(lesson.record!.method=='leave')Text('leaveApprovedResult'.tr,style:TextStyle(color:p.muted,fontSize:12)),
                ]),
                if(lesson.record!.recordedAt!=null)Padding(padding:const EdgeInsets.only(top:6),
                  child:Text(_date(lesson.record!.recordedAt!,data.timeZone),style:TextStyle(color:p.muted,fontSize:12))),
                if(lesson.record!.reason!=null)Text(lesson.record!.reason!,style:TextStyle(color:p.muted,fontSize:12)),
              ]else ...[
                Text('${lesson.studentCount??0} ${'recStudents'.tr}',style:TextStyle(color:p.muted)),
                TextButton.icon(onPressed:()=>_detail(lesson),icon:const Icon(Icons.fact_check_outlined),
                  label:Text('recRoster'.tr)),
              ],
            ]))),
          if(widget.refresh==null||MediaQuery.sizeOf(context).width>=700)TextButton.icon(onPressed:()=>_move(_offset),icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr)),
        ],
      ]);
    });
  }
}
class AttendanceLessonRecordsPage extends StatefulWidget{
  final String uid,schoolId,lessonId,lessonTitle;
  const AttendanceLessonRecordsPage({super.key,required this.uid,required this.schoolId,
    required this.lessonId,required this.lessonTitle});
  @override
  State<AttendanceLessonRecordsPage> createState()=>_AttendanceLessonRecordsPageState();
}
class _AttendanceLessonRecordsPageState extends State<AttendanceLessonRecordsPage>{
  late Future<AttendanceRoster> _future=_load();
  bool _saving=false;
  String? _message;
  String _filter='all',_query='';
  final _search=TextEditingController();
  @override void dispose(){_search.dispose();super.dispose();}
  Future<AttendanceRoster> _load()async=>AttendanceRoster.fromJson(
    await _request(widget.uid,widget.schoolId,'records-lesson',{'lessonId':widget.lessonId}),
    schoolId:widget.schoolId,lessonId:widget.lessonId);
  void _refresh()=>setState(()=>_future=_load());
  Future<void> _correct(AttendanceStudentRecord row)async{
    if(_saving)return;
    String selected=AttendanceRecord.editable.contains(row.record.status)?row.record.status:'present';
    String reason='';
    final form=GlobalKey<FormState>();
    final value=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(context,setDialog)=>AlertDialog(title:Text('recManual'.tr),
        content:SizedBox(width:400,child:Form(key:form,child:SingleChildScrollView(
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(row.name.isEmpty?row.uid:row.name,style:const TextStyle(fontWeight:FontWeight.w700)),
            const SizedBox(height:8),Text('recOverrideHint'.tr),
            const SizedBox(height:14),
            DropdownButtonFormField<String>(value:selected,isExpanded:true,
              decoration:InputDecoration(labelText:'recStatus'.tr,border:const OutlineInputBorder()),
              items:AttendanceRecord.editable.map((s)=>DropdownMenuItem(value:s,child:Text(_status(s)))).toList(),
              onChanged:(s){if(s!=null)setDialog(()=>selected=s);}),
            const SizedBox(height:12),
            TextFormField(onChanged:(v)=>reason=v,maxLength:200,maxLines:1,
              decoration:InputDecoration(labelText:'recReason'.tr,border:const OutlineInputBorder()),
              validator:(s)=>(s??'').trim().length<3?'recReasonRequired'.tr:null),
          ])))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('cancel'.tr)),
          FilledButton(onPressed:(){
            if(form.currentState?.validate()==true)Navigator.pop(ctx,{'status':selected,'reason':reason.trim()});
          },child:Text('recSave'.tr)),
        ])));
    if(!mounted||value==null)return;
    setState((){_saving=true;_message=null;});
    try{
      final result=await _request(widget.uid,widget.schoolId,'records-correct',{
        'lessonId':widget.lessonId,'studentUid':row.uid,'expectedRevision':row.record.revision,...value});
      if(result['lessonId']!=widget.lessonId||result['studentUid']!=row.uid)throw const FormatException('Wrong record.');
      if(mounted)setState(()=>_message='recSaved'.tr);
    }catch(e){if(mounted)setState(()=>_message=_error(e));}
    finally{if(mounted)setState((){_saving=false;_future=_load();});}
  }
  Future<void> _history(AttendanceStudentRecord row,String zone)async{
    final future=_request(widget.uid,widget.schoolId,'records-history',{
      'lessonId':widget.lessonId,'studentUid':row.uid});
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('recAudit'.tr),
      content:SizedBox(width:440,child:FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,snapshot){
        if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
        if(snapshot.hasError)return Text(_error(snapshot.error!));
        try{
          final raw=snapshot.data!;
          if(raw['lessonId']!=widget.lessonId||raw['studentUid']!=row.uid)throw const FormatException();
          final entries=recordItems(raw['items'],30).map(AttendanceAudit.fromJson).toList();
          if(entries.isEmpty)return Text('recNoAudit'.tr);
          return SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            for(final a in entries)Padding(padding:const EdgeInsets.only(bottom:12),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${_status(a.previousStatus)} → ${_status(a.status)}',style:const TextStyle(fontWeight:FontWeight.w700)),
                Text(a.reason),
                Text('${_date(a.changedAt,zone)} · ${a.changedBy}',style:const TextStyle(fontSize:12)),
                const Divider(),
              ])),
            if(raw['truncated']==true)Text('recAuditLimited'.tr),
          ]));
        }catch(_){return Text('attError'.tr);}
      })),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('attDone'.tr))]));
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.background,
      foregroundColor:p.ink,title:Text('recRoster'.tr),actions:[
        IconButton(tooltip:'leaveReviewTitle'.tr,icon:const Icon(Icons.event_busy_outlined),
          onPressed:_saving?null:()async{
            await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>LeaveLessonPage(
              uid:widget.uid,schoolId:widget.schoolId,role:'lecturer',lessonId:widget.lessonId,lessonTitle:widget.lessonTitle)));
            if(mounted)_refresh();
          }),
      ]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:FutureBuilder<AttendanceRoster>(future:_future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
          final data=snapshot.data;
          if(snapshot.hasError||data==null)return ListView(padding:const EdgeInsets.all(20),children:[
            _panel(p,Text(_error(snapshot.error??const FormatException()))),
            TextButton(onPressed:_refresh,child:Text('workspaceRefresh'.tr)),
          ]);
          final rows=data.students.where((s)=>(_filter=='all'||s.record.status==_filter)&&
            (_query.isEmpty||s.name.toLowerCase().contains(_query)||s.uid.toLowerCase().contains(_query))).toList();
          final counts=data.counts;
          return RefreshIndicator(onRefresh:()async{if(_saving)return;_refresh();try{await _future;}catch(_){}},
            child:CustomScrollView(physics:const AlwaysScrollableScrollPhysics(),slivers:[
              SliverPadding(padding:const EdgeInsets.fromLTRB(18,18,18,10),sliver:SliverList(delegate:SliverChildListDelegate([
                WorkspaceScopeHeader(icon:Icons.groups_outlined,title:widget.lessonTitle,
                  scope:'${_date(data.lesson.startAt,data.timeZone)} · ${data.students.length} ${'recStudents'.tr}'),
                const SizedBox(height:12),
                WorkspaceMetricGrid(metrics:attendanceMetrics(counts,complete:true)),
                const SizedBox(height:8),
                Text('${_status('pending')}: ${counts['pending']} · ${_status('unrecorded')}: ${counts['unrecorded']}',
                  style:TextStyle(color:p.muted,fontSize:12)),
                if(!data.canCorrect)Padding(padding:const EdgeInsets.only(top:10),child:Text('recErr_CORRECTION_TOO_EARLY'.tr)),
                if(_message!=null)Padding(padding:const EdgeInsets.only(top:10),child:AuthInlineFeedback(message:_message!,success:_message=='recSaved'.tr)),
                const SizedBox(height:14),
                TextField(key:const Key('v2-roster-search'),controller:_search,onChanged:(value)=>setState(()=>_query=value.trim().toLowerCase()),
                  decoration:InputDecoration(prefixIcon:const Icon(Icons.search),
                    labelText:attendanceUiText('Tìm sinh viên','Find student'),border:const OutlineInputBorder())),
                const SizedBox(height:10),
                Wrap(spacing:8,runSpacing:4,children:[
                  for(final status in ['all',...AttendanceRecord.statuses])
                    ChoiceChip(key:ValueKey('v2-roster-filter-$status'),
                      label:Text(status=='all'?'recAll'.tr:_status(status)),selected:_filter==status,
                      onSelected:(_)=>setState(()=>_filter=status)),
                ]),
                Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:_saving?null:_refresh,
                  icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr))),
                if(rows.isEmpty)_panel(p,Text(_query.isEmpty?'recEmptyRoster'.tr:
                  attendanceUiText('Không tìm thấy sinh viên phù hợp','No matching students'))),
              ]))),
              SliverPadding(padding:const EdgeInsets.fromLTRB(18,0,18,18),sliver:SliverList(delegate:SliverChildBuilderDelegate(
                (context,index){
                  final row=rows[index],display=row.name.trim().isEmpty?row.uid:row.name;
                  return Padding(padding:const EdgeInsets.only(bottom:9),
                    child:_panel(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        CircleAvatar(backgroundColor:p.accentSoft,foregroundColor:p.accent,
                          child:const Icon(Icons.person_outline)),
                        const SizedBox(width:10),
                        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                          Text(display,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
                          const SizedBox(height:6),
                          Wrap(spacing:8,runSpacing:5,crossAxisAlignment:WrapCrossAlignment.center,children:[
                            _chip(row.record.status),
                            if(row.record.method=='manual')Text('recManual'.tr,style:TextStyle(color:p.muted,fontSize:12)),
                            if(row.record.method=='leave')Text('leaveApprovedResult'.tr,style:TextStyle(color:p.muted,fontSize:12)),
                          ]),
                        ])),
                      ]),
                      if(row.record.reason!=null)Padding(padding:const EdgeInsets.only(top:6),
                        child:Text(row.record.reason!,style:TextStyle(color:p.muted,fontSize:12))),
                      if(row.record.recordedAt!=null)Text(_date(row.record.recordedAt!,data.timeZone),
                        style:TextStyle(color:p.muted,fontSize:12)),
                      Wrap(spacing:8,children:[
                        TextButton.icon(onPressed:_saving||!data.canCorrect?null:()=>_correct(row),
                          icon:const Icon(Icons.edit_outlined,size:17),label:Text('recManual'.tr)),
                        TextButton.icon(onPressed:_saving?null:()=>_history(row,data.timeZone),
                          icon:const Icon(Icons.history,size:17),label:Text('recAudit'.tr)),
                      ]),
                    ])));
                },childCount:rows.length))),
            ]));
        })))));
  }
}
