import 'package:qr_attendly/models/IndependentTerm.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:qr_attendly/models/LeaveRequest.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

String _state(String value)=>('leaveStatus_'+value).tr;
bool _zonesReady=false;
String _stamp(DateTime value,String zone){
  if(!_zonesReady){tzdata.initializeTimeZones();_zonesReady=true;}
  try{return DateFormat('dd/MM/yyyy HH:mm').format(tz.TZDateTime.from(value,tz.getLocation(zone)));}
  catch(_){return DateFormat('dd/MM/yyyy HH:mm').format(value.toUtc());}
}
String _error(Object e){
  if(e is QrApiException&&['LEAVE_EXISTS','LEAVE_DEADLINE','LEAVE_CHANGED','INVALID_LEAVE','INVALID_LEAVE_RECORD'].contains(e.code)){
    return ('leaveErr_'+e.code).tr;
  }
  return attendanceError(e);
}
Widget _badge(String status)=>Builder(builder:(context){
  final p=V2Design.of(context);
  final color=switch(status){
    'approved'=>p.success,'rejected'=>p.danger,'pending'=>p.warning,_=>p.muted,
  };
  return V2Badge(label:_state(status),color:color);
});
Widget _card(AuthPalette p,Widget child)=>Container(padding:const EdgeInsets.all(16),
  decoration:BoxDecoration(color:p.panel,border:Border.all(color:p.border),borderRadius:BorderRadius.circular(V2Design.cardRadius)),child:child);
Future<Map<String,dynamic>> _call(String uid,String schoolId,String action,Map<String,dynamic> body)async{
  requireAttendanceAccount(uid);
  final client=attendanceClient(uid);
  try{
    final result=await client.leave(schoolId:schoolId,action:action,data:body);
    requireAttendanceAccount(uid);
    return result;
  }finally{client.close();}
}
class LeaveRequestsPage extends StatefulWidget {
  final String uid,schoolId,role,schoolName;
  final IndependentTerm? independentTerm;
  const LeaveRequestsPage({super.key,required this.uid,required this.schoolId,required this.role,this.schoolName='',this.independentTerm});
  @override
  State<LeaveRequestsPage> createState()=>_LeaveRequestsPageState();
}
class _LeaveRequestsPageState extends State<LeaveRequestsPage>{
  late int _offset=widget.independentTerm?.currentWeek??0;
  late Future<LeaveWeek> _future=_load();
  bool get _student=>widget.role=='student';
  Future<LeaveWeek> _load()async=>LeaveWeek.fromJson(
    await _call(widget.uid,widget.schoolId,'week',{'role':widget.role,'weekOffset':_offset}),
    schoolId:widget.schoolId,role:widget.role);
  void _move(int n)=>setState((){_offset=n;_future=_load();});
  Future<void> _open(LeaveLesson item)async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>LeaveLessonPage(
      uid:widget.uid,schoolId:widget.schoolId,role:widget.role,lessonId:item.id,lessonTitle:item.title)));
    if(mounted)_move(_offset);
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,
      title:Text((_student?'leaveMyRequests':'leaveReviewTitle').tr)),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:FutureBuilder<LeaveWeek>(future:_future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
          final data=snapshot.data;
          if(snapshot.hasError||data==null)return ListView(padding:const EdgeInsets.all(20),children:[
            V2DataState(icon:Icons.cloud_off_outlined,title:_error(snapshot.error??const FormatException()),
              error:true,actionLabel:'workspaceRefresh'.tr,onAction:()=>_move(_offset)),
          ]);
          if(data.source=='unconfigured')return ListView(padding:const EdgeInsets.all(20),children:[
            _card(p,Text('dashboardLeaveUnavailable'.tr,style:TextStyle(color:p.muted))),
          ]);
          final from=DateTime.parse(data.weekStart),to=DateTime.parse(data.weekEnd).subtract(const Duration(days:1));
          return ListView(padding:const EdgeInsets.all(18),children:[
            if(widget.schoolName.isNotEmpty)Text(widget.schoolName,style:TextStyle(color:p.muted)),
            const SizedBox(height:10),
            if(data.source=='demo')Text('apiScheduleDemo'.tr,style:TextStyle(color:p.accent,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            _card(p,Row(children:[
              IconButton(onPressed:_offset<=(widget.independentTerm!=null?0:-12)?null:()=>_move(_offset-1),tooltip:'ttPrevious'.tr,icon:const Icon(Icons.chevron_left)),
              Expanded(child:Text('${DateFormat('dd/MM').format(from)} – ${DateFormat('dd/MM/yyyy').format(to)}',
                textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800))),
              IconButton(onPressed:_offset>=(widget.independentTerm!=null?widget.independentTerm!.weeks-1:12)?null:()=>_move(_offset+1),tooltip:'ttNext'.tr,icon:const Icon(Icons.chevron_right)),
            ])),
            const SizedBox(height:12),
            Text((_student?'leavePickLesson':'leavePickReviewLesson').tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),
            if(data.truncated)Text('ttTruncated'.tr),
            if(data.lessons.isEmpty)V2DataState(icon:Icons.event_available_outlined,title:'recEmptyWeek'.tr),
            for(final item in data.lessons)Padding(padding:const EdgeInsets.only(bottom:10),
              child:Material(color:p.panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(V2Design.cardRadius),
                side:BorderSide(color:p.border)),clipBehavior:Clip.antiAlias,child:InkWell(
                  onTap:()=>_open(item),child:Padding(padding:const EdgeInsets.all(16),child:Row(children:[
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Text(item.title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:16)),
                      const SizedBox(height:5),
                      Text('${_stamp(item.startAt,data.timeZone)} · ${item.room}',style:TextStyle(color:p.muted,fontSize:12)),
                      const SizedBox(height:8),
                      if(_student) ...[
                        if(item.request!=null)_badge(item.request!.status)
                        else Text((item.canSubmit?'leaveSubmit':'leaveClosed').tr,style:TextStyle(color:item.canSubmit?p.accent:p.muted)),
                      ] else Wrap(spacing:7,crossAxisAlignment:WrapCrossAlignment.center,children:[
                        if((item.pendingCount??0)>0)_badge('pending'),
                        Text('${item.pendingCount??0} ${'leavePendingCount'.tr}',style:TextStyle(color:p.muted)),
                      ]),
                    ])),
                    const SizedBox(width:8),Icon(Icons.chevron_right,color:p.accent),
                  ]))))),
            TextButton.icon(onPressed:()=>_move(_offset),icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr)),
          ]);
        })))));
  }
}
class LeaveLessonPage extends StatefulWidget{
  final String uid,schoolId,role,lessonId,lessonTitle;
  const LeaveLessonPage({super.key,required this.uid,required this.schoolId,required this.role,
    required this.lessonId,required this.lessonTitle});
  @override
  State<LeaveLessonPage> createState()=>_LeaveLessonPageState();
}
class _LeaveLessonPageState extends State<LeaveLessonPage>{
  late Future<LeaveLessonDetail> _future=_load();
  bool _busy=false;
  String? _message;
  bool _errorMessage=false;
  String _filter='all';
  bool get _student=>widget.role=='student';
  Future<LeaveLessonDetail> _load()async=>LeaveLessonDetail.fromJson(
    await _call(widget.uid,widget.schoolId,'lesson',{'role':widget.role,'lessonId':widget.lessonId}),
    schoolId:widget.schoolId,role:widget.role,lessonId:widget.lessonId);
  void _refresh()=>setState(()=>_future=_load());
  Future<void> _write(String action,Map<String,dynamic> body)async{
    if(_busy)return;
    setState((){_busy=true;_message=null;});
    try{
      final response=await _call(widget.uid,widget.schoolId,action,{'lessonId':widget.lessonId,...body});
      if(response['lessonId']!=widget.lessonId||response['request'] is! Map<String,dynamic>){
        throw const FormatException('Invalid leave result.');
      }
      final req=LeaveRequest.fromJson(response['request'] as Map<String,dynamic>);
      if(mounted)setState((){_message=_state(req.status);_errorMessage=false;});
    }catch(e){if(mounted)setState((){_message=_error(e);_errorMessage=true;});}
    finally{if(mounted)setState((){_busy=false;_future=_load();});}
  }
  Future<String?> _askReason({required String title,required int max,required int min,String? hint})async{
    String reason='';
    final key=GlobalKey<FormState>();
    return showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),
      content:SizedBox(width:420,child:Form(key:key,child:SingleChildScrollView(child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(hint!=null)...[Text(hint),const SizedBox(height:12)],
          TextFormField(onChanged:(v)=>reason=v,maxLength:max,minLines:2,maxLines:5,
            decoration:InputDecoration(labelText:(min>0?'leaveReason':'leaveOptionalNote').tr,errorMaxLines:3),
            validator:(v)=>(v??'').trim().length<min?'leaveReasonRequired'.tr:null),
        ])))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('cancel'.tr)),
        FilledButton(onPressed:(){if(key.currentState?.validate()==true)Navigator.pop(ctx,reason.trim());},
          child:Text('leaveConfirm'.tr)),
      ],
    ));
  }
  Future<void> _submit()async{
    final reason=await _askReason(title:'leaveSubmit'.tr,max:500,min:5,hint:'leaveSubmitHint'.tr);
    if(mounted&&reason!=null)await _write('submit',{'reason':reason});
  }
  Future<void> _withdraw()async{
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('leaveWithdraw'.tr),content:Text('leaveWithdrawHint'.tr),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('leaveConfirm'.tr)),
      ]));
    if(mounted&&confirmed==true)await _write('withdraw',{});
  }
  Future<void> _review(LeaveRequest request,String decision)async{
    final reason=await _askReason(title:(decision=='approved'?'leaveApprove':'leaveReject').tr,
      max:200,min:decision=='rejected'?3:0,
      hint:decision=='approved'?'leaveApproveHint'.tr:null);
    if(mounted&&reason!=null&&request.studentUid!=null)await _write('review',{
      'studentUid':request.studentUid,'decision':decision,'reason':reason});
  }
  Widget _requestCard(AuthPalette p,LeaveRequest req,String zone,{bool archived=false}) {
    final rejectColor=Theme.of(context).brightness==Brightness.dark
      ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);
    return _card(p,
    Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(!_student)...[
        Text(req.name?.isNotEmpty==true?req.name!:req.studentUid??'—',
          style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:16)),
        const SizedBox(height:8),
      ],
      _badge(req.status),
      const SizedBox(height:9),
      Text('leaveReason'.tr,style:TextStyle(color:p.muted,fontSize:12)),
      const SizedBox(height:4),Text(req.reason,style:TextStyle(color:p.ink)),
      const SizedBox(height:9),
      Text('${'leaveSubmittedAt'.tr}: ${_stamp(req.createdAt,zone)}',style:TextStyle(color:p.muted,fontSize:12)),
      if(req.reviewedAt!=null) ...[
        const SizedBox(height:5),Text('${'leaveReviewedAt'.tr}: ${_stamp(req.reviewedAt!,zone)}',
          style:TextStyle(color:p.muted,fontSize:12)),
        if(req.reviewReason?.isNotEmpty==true)Text('${'leaveReviewNote'.tr}: ${req.reviewReason}',style:TextStyle(color:p.ink)),
      ],
      if(req.withdrawnAt!=null)Text('${'leaveWithdraw'.tr}: ${_stamp(req.withdrawnAt!,zone)}',style:TextStyle(color:p.muted,fontSize:12)),
      if(req.status=='approved')Padding(padding:const EdgeInsets.only(top:8),
        child:Text('leaveApproveHint'.tr,style:TextStyle(color:p.muted,fontSize:12))),
      if(req.status=='pending'&&!archived) ...[
        const SizedBox(height:12),
        if(_student)OutlinedButton.icon(
          key:const Key('leave-withdraw'),
          onPressed:_busy?null:_withdraw,
          style:OutlinedButton.styleFrom(foregroundColor:p.accent,iconColor:p.accent,
            disabledForegroundColor:p.muted,disabledIconColor:p.muted,
            side:BorderSide(color:_busy?p.border:p.accent),
            textStyle:const TextStyle(fontFamily:V2Design.fontFamily,fontWeight:FontWeight.w700)),
          icon:const Icon(Icons.undo,size:18),label:Text('leaveWithdraw'.tr))
        else Wrap(spacing:10,runSpacing:8,children:[
          FilledButton.icon(onPressed:_busy?null:()=>_review(req,'approved'),
            style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
            icon:const Icon(Icons.check,size:18),label:Text('leaveApprove'.tr)),
          OutlinedButton.icon(onPressed:_busy?null:()=>_review(req,'rejected'),
            style:OutlinedButton.styleFrom(
              foregroundColor:rejectColor,iconColor:rejectColor,
              disabledForegroundColor:p.muted,disabledIconColor:p.muted,
              side:BorderSide(color:_busy?p.border:rejectColor),
              textStyle:const TextStyle(fontFamily:V2Design.fontFamily,fontWeight:FontWeight.w700)),
            icon:const Icon(Icons.close,size:18),label:Text('leaveReject'.tr)),
        ]),
      ],
    ]));
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,
      title:Text((_student?'leaveMyRequests':'leaveReviewTitle').tr)),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:FutureBuilder<LeaveLessonDetail>(future:_future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
          final data=snapshot.data;
          if(snapshot.hasError||data==null)return ListView(padding:const EdgeInsets.all(20),children:[
            _card(p,Text(_error(snapshot.error??const FormatException()))),
            TextButton(onPressed:_refresh,child:Text('workspaceRefresh'.tr)),
          ]);
          final lesson=data.lesson;
          final visible=data.requests.where((r)=>_filter=='all'||r.status==_filter).toList();
          return ListView(padding:const EdgeInsets.all(18),children:[
            Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:p.button,borderRadius:BorderRadius.circular(22)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(widget.lessonTitle,style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),
                const SizedBox(height:7),Text('${_stamp(lesson.startAt,data.timeZone)} · ${lesson.room}',
                  style:const TextStyle(color:Colors.white70)),
              ])),
            const SizedBox(height:12),
            if(_message!=null)Padding(padding:const EdgeInsets.only(bottom:10),
              child:Text(_message!,style:TextStyle(color:_errorMessage?Colors.red.shade700:p.accent,fontWeight:FontWeight.w700))),
            if(data.archived)Text('independentArchived'.tr),
            if(_busy)const LinearProgressIndicator(),
            if(_student) ...[
              if(lesson.request!=null)_requestCard(p,lesson.request!,data.timeZone,archived:data.archived)
              else _card(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text((lesson.canSubmit?'leaveNoRequest':'leaveClosed').tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
                if(lesson.deadline!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),
                  child:Text('${'leaveDeadline'.tr}: ${_stamp(lesson.deadline!,data.timeZone)}',style:TextStyle(color:p.muted))),
                if(lesson.canSubmit)FilledButton.icon(onPressed:_busy?null:_submit,
                  style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
                  icon:const Icon(Icons.edit_note),label:Text('leaveSubmit'.tr)),
              ])),
            ] else ...[
              _card(p,Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
                for(final status in LeaveRequest.states)
                  Text('${_state(status)}: ${data.requests.where((r)=>r.status==status).length}',style:TextStyle(color:p.ink,fontSize:13)),
              ])),
              const SizedBox(height:9),
              DropdownButton<String>(value:_filter,isExpanded:true,items:['all',...LeaveRequest.states].map((s)=>
                DropdownMenuItem(value:s,child:Text(s=='all'?'recAll'.tr:_state(s)))).toList(),
                onChanged:(s){if(s!=null)setState(()=>_filter=s);}),
              if(visible.isEmpty)_card(p,Text('leaveNoRequests'.tr,style:TextStyle(color:p.muted))),
              for(final req in visible)Padding(padding:const EdgeInsets.only(bottom:10),child:_requestCard(p,req,data.timeZone,archived:data.archived)),
            ],
            TextButton.icon(onPressed:_busy?null:_refresh,icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr)),
          ]);
        })))));
  }
}
