import 'dart:math';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/CameraPermissionFeedback.dart';
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

Future<Map<String,dynamic>> _call(String uid,String action,Map<String,dynamic> data)async{
  requireAttendanceAccount(uid);
  final client=attendanceClient(uid);
  try{
    final result=await client.independentClass(action,data);
    requireAttendanceAccount(uid);
    return result;
  }finally{client.close();}
}
String _error(Object e){
  const known={'INVALID_CLASS','INVALID_CLASS_TIME','CLASS_FULL','CLASS_LIMIT','CLASS_ENDED',
    'OWN_CLASS','INVITE_UNAVAILABLE','INVITE_CHANGED','TERM_ARCHIVED','CLASS_UNAVAILABLE','TEACHING_CONFLICT','TEACHING_SCOPE_UNAVAILABLE'};
  return e is QrApiException&&known.contains(e.code)?('independentErr_'+e.code).tr:'workspaceActionFailed'.tr;
}
DateTime _vnNow()=>DateTime.now().toUtc().add(const Duration(hours:7));

class _Meeting {
  DateTime date;
  TimeOfDay start=const TimeOfDay(hour:8,minute:0),end=const TimeOfDay(hour:10,minute:0);
  final room=TextEditingController();
  _Meeting(this.date);
  DateTime instant(TimeOfDay t)=>DateTime.utc(date.year,date.month,date.day,t.hour,t.minute)
    .subtract(const Duration(hours:7));
  void dispose()=>room.dispose();
}

class CreateIndependentClassPage extends StatefulWidget {
  final String uid,initialSchool;
  final Widget? bottomNavigationBar;
  const CreateIndependentClassPage({super.key,required this.uid,this.initialSchool='',this.bottomNavigationBar});
  @override
  State<CreateIndependentClassPage> createState()=>_CreateIndependentClassPageState();
}
class _CreateIndependentClassPageState extends State<CreateIndependentClassPage>{
  final _form=GlobalKey<FormState>();
  late final _school=TextEditingController(text:widget.initialSchool);
  final _title=TextEditingController(),_course=TextEditingController(),_section=TextEditingController();
  final _weeks=TextEditingController(text:'15');
  late final _year=TextEditingController(text:_defaultYear());
  late final List<_Meeting> _meetings=[_Meeting(_vnNow().add(const Duration(days:1)))];
  late final String _requestId=List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  String _semester='1';
  bool _busy=false;
  String? _message;
  String _defaultYear(){
    final n=_vnNow(),start=n.month>=8?n.year:n.year-1;
    return '$start-${start+1}';
  }
  @override
  void dispose(){
    for(final c in [_school,_title,_course,_section,_weeks,_year]){c.dispose();}
    for(final m in _meetings){m.dispose();}
    super.dispose();
  }
  Widget _field(TextEditingController c,String label,int max,{bool optional=false,bool numeric=false,String? Function(String)? validate})=>
    Padding(padding:const EdgeInsets.only(bottom:12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ExcludeSemantics(child:Text(label.tr,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:13))),
      const SizedBox(height:6),
      Semantics(label:label.tr,child:TextFormField(controller:c,
        enabled:!_busy,maxLength:max,keyboardType:numeric?TextInputType.number:TextInputType.text,
        decoration:const InputDecoration(border:OutlineInputBorder(),counterText:''),
        validator:(v){
          final value=(v??'').trim();
          if(!optional&&value.isEmpty)return 'independentRequired'.tr;
          return validate?.call(value);
        })),
      ]));
  Future<void> _pickDate(_Meeting m)async{
    final n=_vnNow(),today=DateTime(n.year,n.month,n.day);
    final picked=await showDatePicker(context:context,initialDate:DateTime(m.date.year,m.date.month,m.date.day),
      firstDate:today,lastDate:today.add(const Duration(days:365)));
    if(mounted&&picked!=null)setState(()=>m.date=picked);
  }
  Future<void> _pickTime(_Meeting m,bool start)async{
    final picked=await showTimePicker(context:context,initialTime:start?m.start:m.end);
    if(mounted&&picked!=null)setState((){if(start){m.start=picked;}else{m.end=picked;}});
  }
  Future<void> _save()async{
    if(_busy||_form.currentState?.validate()!=true)return;
    final meetings=_meetings.map((m)=>{'startAt':m.instant(m.start).toIso8601String(),
      'endAt':m.instant(m.end).toIso8601String(),'room':m.room.text.trim()}).toList();
    if(_meetings.any((m)=>!m.instant(m.end).isAfter(m.instant(m.start))||!m.instant(m.start).isAfter(DateTime.now()))){
      setState(()=>_message='independentErr_INVALID_CLASS_TIME'.tr);return;
    }
    setState((){_busy=true;_message=null;});
    try{
      await _call(widget.uid,'create',{'requestId':_requestId,'schoolName':_school.text.trim(),
        'title':_title.text.trim(),'courseCode':_course.text.trim(),'sectionCode':_section.text.trim(),
        'academicYear':_year.text.trim(),'semester':_semester,'weeks':int.parse(_weeks.text.trim()),'meetings':meetings});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>_message=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text('independentCreate'.tr)),bottomNavigationBar:_busy?null:widget.bottomNavigationBar,
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),
      child:Form(key:_form,child:ListView(padding:EdgeInsets.all(WorkspaceLayout.pageInset(MediaQuery.sizeOf(context).width)),children:[
        Text(homeText('Tạo lớp tự quản','Create a class'),style:TextStyle(color:V2Design.of(context).ink,fontSize:25,fontWeight:FontWeight.w800)),
        const SizedBox(height:8),V2Notice(message:'independentDisclaimer'.tr),const SizedBox(height:16),
        V2Section(title:homeText('Thông tin lớp','Class information'),children:[
        _field(_school,'independentSchool',120,optional:true),
        _field(_title,'independentTitle',180),_field(_course,'ttCourseCode',80),
        _field(_section,'ttSectionCode',80),
        _field(_year,'ttAcademicYear',9,validate:(v){
          final parts=v.split('-');
          return parts.length==2&&RegExp(r'^20\d\d-20\d\d$').hasMatch(v)&&
            int.parse(parts[1])==int.parse(parts[0])+1?null:'independentYearHint'.tr;
        }),
        DropdownButtonFormField<String>(value:_semester,decoration:InputDecoration(labelText:'ttSemester'.tr,border:const OutlineInputBorder()),
          items:[for(final s in ['1','2','3']) DropdownMenuItem(value:s,child:Text(s))],
          onChanged:_busy?null:(v)=>setState(()=>_semester=v??'1')),
        const SizedBox(height:12),
        _field(_weeks,'independentWeeks',2,numeric:true,validate:(v){
          final n=int.tryParse(v);return n!=null&&n>=1&&n<=24?null:'independentWeeksHint'.tr;
        }),
         ]),
        V2Heading(title:'independentMeeting'.tr,leading:const V2IconBox(icon:Icons.calendar_month_outlined)),
        const SizedBox(height:8),Text('independentMeetingHint'.tr),const SizedBox(height:10),
        for(final m in _meetings) V2Panel(key:ObjectKey(m),child:Padding(padding:const EdgeInsets.all(4),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Expanded(child:Text('${'independentMeeting'.tr} ${_meetings.indexOf(m)+1}',
                style:Theme.of(context).textTheme.titleMedium)),
              if(_meetings.length>1)IconButton(onPressed:_busy?null:(){
                setState(()=>_meetings.remove(m));
                // Dispose after its field has been unmounted.
                WidgetsBinding.instance.addPostFrameCallback((_)=>m.dispose());
              },icon:const Icon(Icons.delete_outline)),
            ]),
            OutlinedButton.icon(onPressed:_busy?null:()=>_pickDate(m),icon:const Icon(Icons.calendar_today),
              label:Text(DateFormat('dd/MM/yyyy').format(m.date))),
            Row(children:[
              Expanded(child:OutlinedButton(onPressed:_busy?null:()=>_pickTime(m,true),
                child:Text(m.start.format(context)))),
              const Text(' – '),
              Expanded(child:OutlinedButton(onPressed:_busy?null:()=>_pickTime(m,false),
                child:Text(m.end.format(context)))),
            ]),
            _field(m.room,'ttRoom',120),
          ]))),
        if(_meetings.length<3)TextButton.icon(onPressed:_busy?null:()=>setState(()=>
          _meetings.add(_Meeting(_meetings.first.date))),icon:const Icon(Icons.add),label:Text('independentAddMeeting'.tr)),
        if(_message!=null)V2Notice(message:_message!,tone:V2NoticeTone.danger),
        const SizedBox(height:12),
        FilledButton(onPressed:_busy?null:_save,child:Text(_busy?'independentWorking'.tr:'independentCreate'.tr)),
      ])))))));
}

class JoinIndependentClassPage extends StatefulWidget {
  final String uid;
  final Widget? bottomNavigationBar;
  const JoinIndependentClassPage({super.key,required this.uid,this.bottomNavigationBar});
  @override
  State<JoinIndependentClassPage> createState()=>_JoinIndependentClassPageState();
}
class _JoinIndependentClassPageState extends State<JoinIndependentClassPage>{
  final _code=TextEditingController();
  bool _busy=false;
  String? _errorMessage;
  Map<String,dynamic>? _preview;
  String? _previewCode;
  @override
  void dispose(){_code.dispose();super.dispose();}
  Future<void> _join()async{
    if(_busy)return;
    if(!RegExp(r'^qrc1\.[a-f0-9]{32}$').hasMatch(_code.text.trim().toLowerCase())){
      setState(()=>_errorMessage='independentErr_INVITE_UNAVAILABLE'.tr);return;
    }
    setState((){_busy=true;_errorMessage=null;});
    try{
      final code=_code.text.trim().toLowerCase();
      if(_preview==null||_previewCode!=code){
        final result=await _call(widget.uid,'join-preview',{'code':code});
        if(mounted)setState((){_preview=result;_previewCode=code;});
      }else{
        await _call(widget.uid,'join',{'code':code,'expectedClassId':_preview!['classId']});
        if(mounted)Navigator.pop(context,true);
      }
    }catch(e){if(mounted)setState(()=>_errorMessage=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _scan()async{
    final code=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const _ClassInviteScanner()));
    if(mounted&&code!=null)setState((){_code.text=code;_preview=null;_previewCode=null;});
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text('independentJoin'.tr)),bottomNavigationBar:_busy?null:widget.bottomNavigationBar,body:WorkspaceDetailList(maxWidth:620,children:[
        Text(homeText('Tham gia lớp tự quản','Join a class'),style:TextStyle(color:V2Design.of(context).ink,fontSize:25,fontWeight:FontWeight.w800)),const SizedBox(height:8),
        V2Notice(message:'independentJoinHint'.tr),const SizedBox(height:16),
        V2Section(title:'independentCode'.tr,children:[
        TextField(controller:_code,enabled:!_busy,autocorrect:false,enableSuggestions:false,
          onChanged:(_)=>setState((){_preview=null;_previewCode=null;_errorMessage=null;}),
          decoration:InputDecoration(labelText:'independentCode'.tr,border:const OutlineInputBorder())),
        const SizedBox(height:12),
        OutlinedButton.icon(onPressed:_busy?null:_scan,icon:const Icon(Icons.qr_code_scanner),label:Text('independentScan'.tr)),
         ]),
        if(_errorMessage!=null)V2Notice(message:_errorMessage!,tone:V2NoticeTone.danger),
        const SizedBox(height:12),
        if(_preview!=null)V2Panel(child:Padding(padding:const EdgeInsets.all(4),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('smartConfirmClass'.tr,style:Theme.of(context).textTheme.titleLarge),
            Text(_preview!['title'].toString()),
            Text('${_preview!['schoolName']} · ${'independentDisclaimer'.tr}'),
            Text('${'ttCourseCode'.tr}: ${_preview!['courseCode']}'),
            Text('${'ttSectionCode'.tr}: ${_preview!['sectionCode']}'),
            Text('${_preview!['academicYear']} · ${'ttSemester'.tr} ${_preview!['semester']}'),
            if(_preview!['alreadyJoined']==true)Text('smartAlreadyJoined'.tr)
            else ...[
              Text('${'smartUpcoming'.tr}: ${_preview!['upcomingCount']}'),
              for(final raw in (_preview!['upcoming'] as List? ?? []))
                Text('${DateFormat('EEE dd/MM HH:mm').format(DateTime.parse(raw['startAt'] as String).toUtc().add(const Duration(hours:7)))} · ${raw['room']}'),
            ],
          ]))),
        FilledButton(onPressed:_busy?null:_join,child:Text(_busy?'independentWorking'.tr:
          (_preview==null?'smartCheckInvite':'smartConfirmJoin').tr)),
      ])));
}

class _ClassInviteScanner extends StatefulWidget{
  const _ClassInviteScanner();
  @override
  State<_ClassInviteScanner> createState()=>_ClassInviteScannerState();
}
class _ClassInviteScannerState extends State<_ClassInviteScanner>{
  bool _finished=false;
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('independentScan'.tr)),
    body:MobileScanner(errorBuilder:(_,error,__){
      if(!_finished){
        _finished=true;
        WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)returnFromCameraFailure(context,error);});
      }
      return const ColoredBox(color:Colors.black);
    },onDetect:(capture){
      if(_finished||!mounted||ModalRoute.of(context)?.isCurrent!=true)return;
      for(final barcode in capture.barcodes){
        final code=barcode.rawValue?.trim().toLowerCase();
        if(code!=null&&RegExp(r'^qrc1\.[a-f0-9]{32}$').hasMatch(code)){
          _finished=true;Navigator.pop(context,code);return;
        }
      }
    }));
}

class IndependentInvitePage extends StatefulWidget{
  final String uid,classId;
  const IndependentInvitePage({super.key,required this.uid,required this.classId});
  @override
  State<IndependentInvitePage> createState()=>_IndependentInvitePageState();
}
class _IndependentInvitePageState extends State<IndependentInvitePage>{
  late Future<Map<String,dynamic>> _future=_load('invite');
  Future<Map<String,dynamic>> _load(String action)=>_call(widget.uid,action,{'classId':widget.classId});
  void _refresh(String action)=>setState(()=>_future=_load(action));
  Future<void> _rotate()async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('independentRotate'.tr),content:Text('independentRotateHint'.tr),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('independentRotate'.tr))]));
    if(mounted&&yes==true)_refresh('rotate');
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('independentInvite'.tr)),
    body:SafeArea(child:FutureBuilder<Map<String,dynamic>>(future:_future,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      final d=snapshot.data;
      if(snapshot.hasError||d==null)return Center(child:V2DataState(icon:Icons.cloud_off_outlined,title:_error(snapshot.error??const FormatException()),error:true,actionLabel:'workspaceRefresh'.tr,onAction:()=>_refresh('invite')));
      final code=d['code'] as String?,archived=d['archived']==true;
      final expiry=DateTime.tryParse(d['expiresAt']?.toString()??'');
      return ListView(padding:const EdgeInsets.all(20),children:[
        V2Panel(child:V2Heading(title:d['title']?.toString()??'',leading:const V2IconBox(icon:Icons.groups_outlined),
          subtitle:'${'independentEnrollment'.tr}: ${d['studentCount']} / 120')),
        const SizedBox(height:16),
        if(archived)V2Notice(message:'independentArchived'.tr,tone:V2NoticeTone.warning)
        else ...[
          if(code!=null)...[
            V2Panel(child:Center(child:QrImageView(data:code,size:200,backgroundColor:Colors.white))),
            const SizedBox(height:12),SelectableText(code,textAlign:TextAlign.center),
            TextButton.icon(onPressed:() async{
              await Clipboard.setData(ClipboardData(text:code));
              if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('independentCopied'.tr)));
            },icon:const Icon(Icons.copy),label:Text('independentCopy'.tr)),
            if(expiry!=null)Text('${'independentExpires'.tr}: ${DateFormat('dd/MM/yyyy HH:mm').format(expiry.toUtc().add(const Duration(hours:7)))} (UTC+7)'),
          ]else Text('independentInviteExpired'.tr),
          const SizedBox(height:12),OutlinedButton(onPressed:_rotate,child:Text('independentRotate'.tr)),
        ],
      ]);
    })));
}
