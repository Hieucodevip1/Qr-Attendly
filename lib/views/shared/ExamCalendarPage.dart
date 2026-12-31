import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'dart:math';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
String get examCalendarTitle=>_t('Lịch thi','Exam calendar');
bool _zonesReady=false;
tz.Location _location(String name){
  if(!_zonesReady){tzdata.initializeTimeZones();_zonesReady=true;}
  return tz.getLocation(name);
}
DateTime _civil(DateTime d)=>DateTime(d.year,d.month,d.day);
DateTime _local(String value,String zone)=>tz.TZDateTime.from(DateTime.parse(value),_location(zone));
String _iso(DateTime date,String zone)=>tz.TZDateTime(_location(zone),date.year,date.month,date.day,date.hour,date.minute).toUtc().toIso8601String();
String _range(DateTime start,DateTime end,String zone)=>
  '${DateFormat('dd/MM/yyyy HH:mm').format(start)} – ${DateFormat('dd/MM/yyyy HH:mm').format(end)} ($zone)';
String _mode(String mode)=>switch(mode){
  'online'=>_t('Trực tuyến','Online'),
  'other'=>_t('Hình thức khác','Other'),
  _=>_t('Trực tiếp','In person'),
};
String _error(Object e){
  if(e is QrApiException){
    if(e.code=='EXAM_CHANGED')return _t('Lịch thi hoặc danh sách lớp vừa thay đổi. Hãy tải lại và xem trước.','Exam or roster changed. Reload and preview again.');
    if(e.status==401||e.status==403||e.code=='ACCOUNT_CHANGED')return _t('Không còn quyền truy cập. Kiểm tra tài khoản hoặc trường.','Access changed. Check your account or school.');
  }
  return _t('Chưa lấy được dữ liệu lịch thi. Vui lòng thử lại.','Exam data is unavailable. Try again.');
}

class ExamCalendarPage extends StatefulWidget{
  const ExamCalendarPage({super.key,required this.uid,required this.schoolId,required this.role,required this.schoolName,this.header});
  final String uid,schoolId,role,schoolName;
  final Widget? header;
  @override State<ExamCalendarPage> createState()=>_ExamCalendarPageState();
}
class _ExamCalendarPageState extends State<ExamCalendarPage>{
  late DateTime _month=DateTime(DateTime.now().year,DateTime.now().month);
  String _zone='Asia/Ho_Chi_Minh';
  List<Map<String,dynamic>> _items=[];
  bool _busy=false;
  String? _failure,_cursor,_academicYear,_semester;
  bool get _admin=>widget.role=='school_admin';
  @override void initState(){super.initState();_load();}
  Future<Map<String,dynamic>> _request(String action,Map<String,dynamic> data)async{
    requireAttendanceAccount(widget.uid);
    final client=attendanceClient(widget.uid);
    try{
      final result=await client.exams(schoolId:widget.schoolId,role:widget.role,action:action,data:data);
      requireAttendanceAccount(widget.uid);
      return result;
    }finally{client.close();}
  }
  List<Map<String,dynamic>> _maps(Object? rows){
    if(rows is! List)throw const FormatException();
    return rows.map((row)=>Map<String,dynamic>.from(row as Map)).toList();
  }
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_failure=null;if(!more){_items=[];_cursor=null;}});

    try{
      Map<String,dynamic> range()=>{
        if(_academicYear==null)...{'from':_iso(_month,_zone),'until':_iso(DateTime(_month.year,_month.month+1),_zone)}
        else ...{'academicYear':_academicYear,'semester':_semester},
        if(more)'cursor':_cursor,
      };
      var data=await _request('list',range());
      if(!mounted)return;
      final zone=data['timeZone'] as String;
      _location(zone);
      if(zone!=_zone){if(more)throw const FormatException();_zone=zone;data=await _request('list',range());}
      if(mounted)setState((){_items=[..._items,..._maps(data['items'])];_cursor=data['nextCursor'] as String?;});
    }catch(e){if(mounted)setState((){_failure=_error(e);if(e is QrApiException&&(e.status==401||e.status==403||e.code=='ACCOUNT_CHANGED')){_items=[];_cursor=null;}});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _move(int delta){
    if(_busy)return;
    final next=DateTime(_month.year,_month.month+delta);
    if(next.year<2020||next.year>2099)return;
    setState(()=>_month=next);_load();
  }
  Future<void> _chooseMonth()async{
    final selected=await showDatePicker(context:context,initialDate:_month,firstDate:DateTime(2020),lastDate:DateTime(2099,12,31),
      helpText:_t('Chọn tháng và năm','Choose month and year'));
    if(!mounted||selected==null)return;
    setState((){_month=DateTime(selected.year,selected.month);_academicYear=null;_semester=null;});
    await _load();
  }
  Future<void> _chooseTerm()async{
    var year=_academicYear??'',semester=_semester??'';
    final form=GlobalKey<FormState>();
    final result=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Tìm theo năm học và học kỳ','Find by academic year and term')),
      content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(initialValue:year,maxLength:80,onChanged:(v)=>year=v.trim(),
          decoration:InputDecoration(labelText:_t('Năm học (ví dụ 2026-2027)','Academic year (e.g. 2026-2027)')),
          validator:(v)=>v==null||v.trim().isEmpty?_t('Nhập năm học','Enter academic year'):null),
        TextFormField(initialValue:semester,maxLength:80,onChanged:(v)=>semester=v.trim(),
          decoration:InputDecoration(labelText:_t('Mã học kỳ theo trường (ví dụ HK01)','School term code (e.g. HK01)')),
          validator:(v)=>v==null||v.trim().isEmpty?_t('Nhập mã học kỳ','Enter term code'):null),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Hủy','Cancel'))),
        FilledButton(onPressed:(){if(form.currentState?.validate()==true)Navigator.pop(ctx,true);},
          child:Text(_t('Tìm','Find')))]));
    if(!mounted||result!=true)return;
    setState((){_academicYear=year;_semester=semester;});
    await _load();
  }
  Future<void> _import()async{
    final result=await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder:(_)=>_ExamImportPage(request:_request,zone:_zone)));
    if(mounted&&result==true)await _load();
  }
  Future<void> _edit([Map<String,dynamic>? item])async{
    final result=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>_ExamEditor(
      request:_request,zone:_zone,existing:item)));
    if(mounted&&result==true)await _load();
  }
  Future<void> _cancel(Map<String,dynamic> item)async{
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Hủy lịch thi?','Cancel exam?')),content:Text(item['title'] as String),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Quay lại','Back'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Xác nhận hủy','Confirm cancellation')))]));
    if(!mounted||confirm!=true||_busy)return;
    setState(()=>_busy=true);
    try{await _request('cancel',{'id':item['id'],'revision':item['revision']});}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_error(e))));}
    finally{if(mounted){setState(()=>_busy=false);await _load();}}
  }
  @override Widget build(BuildContext context) {
    final content=SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),
      child:RefreshIndicator(onRefresh:_load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),
        padding:const EdgeInsets.fromLTRB(17,16,17,24),children:[
          if(widget.header!=null)widget.header!,
          V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(widget.header==null)Text(widget.schoolName,style:Theme.of(context).textTheme.titleMedium),
          Wrap(spacing:8,children:[
            if(widget.header!=null)TextButton.icon(onPressed:_busy?null:_load,
              icon:const Icon(Icons.refresh),label:Text(_t('Tải lại','Refresh'))),
            TextButton.icon(key:const Key('exam-filter-term'),onPressed:_busy?null:_chooseTerm,
              icon:const Icon(Icons.filter_alt_outlined),label:Text(_t('Năm học / học kỳ','Academic year / term'))),
            if(_academicYear!=null)TextButton(onPressed:_busy?null:(){setState((){_academicYear=null;_semester=null;});_load();},
              child:Text(_t('Xem theo tháng','View by month'))),
          ]),
          if(_academicYear!=null)Text('$_academicYear · $_semester',style:Theme.of(context).textTheme.titleLarge)
          else Row(children:[
            IconButton(onPressed:_busy?null:()=>_move(-1),icon:const Icon(Icons.chevron_left)),
            Expanded(child:TextButton(onPressed:_busy?null:_chooseMonth,
              child:Text(DateFormat('MM/yyyy').format(_month),textAlign:TextAlign.center,
                style:Theme.of(context).textTheme.titleLarge))),
            IconButton(onPressed:_busy?null:()=>_move(1),icon:const Icon(Icons.chevron_right)),
          ]),
          ])),
          const SizedBox(height:12),
          if(_busy)const LinearProgressIndicator(),
          if(_failure!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_failure!,error:true,actionLabel:_t('Thử lại','Retry'),onAction:_busy?null:_load),
          if(!_busy&&_failure==null&&_items.isEmpty&&_cursor==null)V2DataState(icon:Icons.event_note_outlined,title:_t('Chưa có lịch thi được công bố trong phạm vi đã chọn.',
            'No exam has been published for the selected period.')),

          for(final item in _items)V2Panel(child:Padding(padding:const EdgeInsets.all(2),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              V2Heading(title:item['title'] as String,leading:const V2IconBox(icon:Icons.assignment_outlined)),
              Text('${item['sectionCode']} · ${item['semester']} · ${item['academicYear']}'),
              Text(_range(_local(item['startAt'] as String,_zone),_local(item['endAt'] as String,_zone),_zone)),
              Text('${item['room']} · ${_mode(item['mode'] as String)}'),
              const SizedBox(height:7),
              V2Badge(label:item['status']=='cancelled'?_t('Đã hủy','Cancelled'):
                (item['revision'] as int)>1?_t('Đã cập nhật','Updated'):_t('Đã công bố','Published'),
                color:item['status']=='cancelled'?V2Design.of(context).danger:V2Design.of(context).success),
              Text('${_t('Cập nhật','Updated')}: ${DateFormat('dd/MM/yyyy HH:mm').format(_local(item['updatedAt'] as String,_zone))}'),
              if(_admin)Wrap(children:[
                TextButton(onPressed:_busy?null:()=>_edit(item),child:Text(_t('Chỉnh sửa','Edit'))),
                if(item['status']!='cancelled')TextButton(onPressed:_busy?null:()=>_cancel(item),child:Text(_t('Hủy lịch thi','Cancel exam'))),
              ]),
            ]))),
          if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_load(more:true),child:Text(_t('Tải thêm lịch thi','Load more exams'))),
        ]),
      ),
    )));
    if(widget.header!=null)return content;
    return Scaffold(
    appBar:AppBar(title:Text(examCalendarTitle),actions:[
      if(_admin)IconButton(onPressed:_busy?null:_import,icon:const Icon(Icons.upload_file),
        tooltip:_t('Nhập file lịch thi','Import exam file')),
      IconButton(
      onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:_t('Tải lại','Refresh'))]),
    floatingActionButton:_admin?FloatingActionButton.extended(onPressed:_busy?null:()=>_edit(),
      icon:const Icon(Icons.add),label:Text(_t('Tạo lịch thi','Create exam'))):null,
    body:content,
  );
  }
}

class _ExamEditor extends StatefulWidget{
  const _ExamEditor({required this.request,required this.zone,this.existing});
  final Future<Map<String,dynamic>> Function(String,Map<String,dynamic>) request;
  final String zone;
  final Map<String,dynamic>? existing;
  @override State<_ExamEditor> createState()=>_ExamEditorState();
}
class _ExamEditorState extends State<_ExamEditor>{
  final _form=GlobalKey<FormState>();
  late final _room=TextEditingController(text:widget.existing?['room'] as String? ?? '');
  late String _modeValue=widget.existing?['mode'] as String? ?? 'in_person';
  late String? _lesson=widget.existing?['lessonId'] as String?;
  late DateTime _start=widget.existing!=null?_local(widget.existing!['startAt'] as String,widget.zone):tz.TZDateTime.now(_location(widget.zone)).add(const Duration(days:1));
  late DateTime _end=widget.existing!=null?_local(widget.existing!['endAt'] as String,widget.zone):_start.add(const Duration(hours:2));
  final _requestId=List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  List<Map<String,dynamic>> _targets=[];
  bool _busy=false;
  String? _failure,_targetCursor;
  DateTime? _targetWeek;
  @override void dispose(){_room.dispose();super.dispose();}
  Future<void> _chooseTeachingWeek()async{
    final date=await showDatePicker(context:context,initialDate:_civil(tz.TZDateTime.now(_location(widget.zone))),
      firstDate:DateTime(2020),lastDate:DateTime(2099,12,31),
      helpText:_t('Chọn một ngày trong tuần có lớp học phần','Choose a date in the course teaching week'));
    if(!mounted||date==null)return;
    final monday=DateTime(date.year,date.month,date.day-date.weekday+1);
    setState((){_targetWeek=monday;_targetCursor=null;_targets=[];});
    await _loadTargets();
  }
  Future<void> _loadTargets({bool more=false})async{
    final monday=_targetWeek;
    if(monday==null||_busy||more&&_targetCursor==null)return;
    setState((){_busy=true;_failure=null;});
    try{
      final result=await widget.request('targets',{'from':_iso(monday,widget.zone),
        'until':_iso(DateTime(monday.year,monday.month,monday.day+7),widget.zone),
        if(more)'cursor':_targetCursor});
      if(mounted)setState((){
        final byId={for(final r in _targets)r['lessonId']:r};
        for(final e in result['targets'] as List){
          final r=Map<String,dynamic>.from(e as Map);byId[r['lessonId']]=r;
        }
        _targets=byId.values.toList();
        _targetCursor=result['nextCursor'] as String?;
        if(widget.existing==null&&!more)_lesson=null;
        if(widget.existing!=null) {
          final prior=widget.existing!;
          _targets=_targets.where((r)=>['sectionCode','academicYear','semester','courseCode'].every((k)=>r[k]==prior[k])).toList();
        }
      });
    }catch(e){if(mounted)setState(()=>_failure=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _pickTime(bool start)async{
    final current=start?_start:_end;
    final date=await showDatePicker(context:context,initialDate:_civil(current),firstDate:DateTime(2020),lastDate:DateTime(2099,12,31));
    if(!mounted||date==null)return;
    final time=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(current));
    if(!mounted||time==null)return;
    final next=DateTime(date.year,date.month,date.day,time.hour,time.minute);
    setState((){
      if(start){_start=next;_end=next.add(const Duration(hours:2));}
      else {_end=next;}
    });
  }
  Future<void> _preview()async{
    if(_busy||_lesson==null||!_form.currentState!.validate())return;
    final start=_iso(_start,widget.zone),end=_iso(_end,widget.zone);
    if(DateTime.parse(end).difference(DateTime.parse(start)).inMinutes<=0||
       DateTime.parse(end).difference(DateTime.parse(start)).inMinutes>1440){
      setState(()=>_failure=_t('Giờ kết thúc phải sau giờ bắt đầu, tối đa 24 giờ.','End must be after start, maximum 24 hours.'));return;
    }
    final existing=widget.existing;
    final payload=<String,dynamic>{'lessonId':_lesson,'startAt':start,'endAt':end,'mode':_modeValue,'room':_room.text.trim(),
      if(existing==null)'requestId':_requestId,if(existing!=null)'id':existing['id'],if(existing!=null)'revision':existing['revision']};
    setState((){_busy=true;_failure=null;});
    try{
      final result=await widget.request('preview',payload);
      if(!mounted)return;
      final item=Map<String,dynamic>.from(result['item'] as Map);
      final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(_t('Xem trước lịch thi','Preview exam')),
        content:SingleChildScrollView(child:Text('${item['title']} · ${item['sectionCode']}\n'
          '${_range(_local(item['startAt'] as String,widget.zone),_local(item['endAt'] as String,widget.zone),widget.zone)}\n'
          '${item['room']} · ${_mode(item['mode'] as String)}\n'
          '${result['studentCount']} ${_t('sinh viên trong lớp','students in class')}')),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Sửa lại','Edit'))),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Công bố','Publish')))]));
      if(!mounted||confirm!=true)return;
      await widget.request('publish',{...payload,'previewHash':result['previewHash']});
      if(mounted)Navigator.of(context).pop(true);
    }catch(e){if(mounted)setState(()=>_failure=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Thiết lập lịch thi','Set exam schedule'))),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
      child:Form(key:_form,child:ListView(padding:const EdgeInsets.all(16),children:[
        if(widget.existing!=null)V2Heading(title:'${widget.existing!['title']}',subtitle:'${widget.existing!['sectionCode']}',leading:const V2IconBox(icon:Icons.assignment_outlined)),
        V2Section(title:_t('Lớp học phần','Course section'),children:[
        OutlinedButton.icon(onPressed:_busy?null:_chooseTeachingWeek,icon:const Icon(Icons.calendar_month),
          label:Text(_t('Tìm lớp học phần theo tuần học','Find course section by teaching week'))),
        if(_targetCursor!=null)TextButton(onPressed:_busy?null:()=>_loadTargets(more:true),child:Text(_t('Tải thêm lớp học phần','Load more course sections'))),
        if(_targets.isNotEmpty)DropdownButtonFormField<String>(
          key:ValueKey('${_targetWeek?.toIso8601String()}:${_targets.length}'),isExpanded:true,
          initialValue:_targets.any((r)=>r['lessonId']==_lesson)?_lesson:null,
          decoration:InputDecoration(labelText:_t('Lớp học phần','Course section')),
          items:_targets.map((r)=>DropdownMenuItem<String>(value:r['lessonId'] as String,
            child:Text('${r['title']} · ${r['sectionCode']}',overflow:TextOverflow.ellipsis))).toList(),
          onChanged:_busy?null:(value)=>setState(()=>_lesson=value)),
        if(_lesson==null)V2Notice(message:_t('Chọn lớp học phần từ thời khóa biểu đã xác nhận.','Select a section from the confirmed timetable.'))
        else TextButton.icon(onPressed:()=>Clipboard.setData(ClipboardData(text:_lesson!)),icon:const Icon(Icons.copy),
          label:Text('${_t('Sao chép mã buổi nguồn','Copy source lesson ID')}: $_lesson')),
        ]),
        V2Section(title:_t('Thời gian và địa điểm','Time and location'),children:[
        TextFormField(controller:_room,enabled:!_busy,maxLength:120,
          decoration:InputDecoration(labelText:_t('Phòng / địa điểm thi','Exam room / location')),
          validator:(v)=>v==null||v.trim().isEmpty?_t('Nhập địa điểm','Enter a location'):null),
        DropdownButtonFormField<String>(initialValue:_modeValue,decoration:InputDecoration(labelText:_t('Hình thức','Mode')),
          items:['in_person','online','other'].map((mode)=>DropdownMenuItem(value:mode,child:Text(_mode(mode)))).toList(),
          onChanged:_busy?null:(v){if(v!=null)setState(()=>_modeValue=v);}),
        ListTile(title:Text(_t('Bắt đầu','Start')),subtitle:Text(DateFormat('dd/MM/yyyy HH:mm').format(_start)),
          trailing:const Icon(Icons.edit_calendar),onTap:_busy?null:()=>_pickTime(true)),
        ListTile(title:Text(_t('Kết thúc','End')),subtitle:Text(DateFormat('dd/MM/yyyy HH:mm').format(_end)),
          trailing:const Icon(Icons.edit_calendar),onTap:_busy?null:()=>_pickTime(false)),
        V2InformationRow(label:_t('Múi giờ trường','School time zone'),value:widget.zone),
        ]),
        if(_failure!=null)V2Notice(message:_failure!,tone:V2NoticeTone.danger),
        if(_busy)const LinearProgressIndicator(),
        const SizedBox(height:16),
        FilledButton(onPressed:_busy||_lesson==null?null:_preview,child:Text(_t('Xem trước','Preview'))),
      ])),
    ))),
  );
}

class _ExamImportPage extends StatefulWidget{
  const _ExamImportPage({required this.request,required this.zone});
  final Future<Map<String,dynamic>> Function(String,Map<String,dynamic>) request;
  final String zone;
  @override State<_ExamImportPage> createState()=>_ExamImportPageState();
}
class _ExamImportPageState extends State<_ExamImportPage>{
  static const header='examKey,lessonId,startAt,endAt,room,mode';
  final _csv=TextEditingController(text:header);
  Map<String,dynamic>? _preview;
  bool _busy=false;
  String? _failure;
  @override void dispose(){_csv.dispose();super.dispose();}
  Future<void> _pick()async{
    if(_busy)return;
    try{
      final result=await FilePicker.pickFiles(type:FileType.custom,
        allowedExtensions:['csv','tsv','txt'],withData:true);
      if(!mounted||result==null)return;
      final bytes=result.files.single.bytes;
      if(bytes==null||bytes.length>128*1024)throw const FormatException();
      setState((){_csv.text=utf8.decode(bytes);_preview=null;_failure=null;});
    }catch(_){if(mounted)setState(()=>_failure=_t('Không đọc được file UTF-8 hoặc file vượt 128 KiB.','Cannot read UTF-8 file or file exceeds 128 KiB.'));}
  }
  Future<void> _run(bool publish)async{
    if(_busy||publish&&_preview==null)return;
    final fingerprint=_preview?['previewHash'];
    setState((){_busy=true;_failure=null;if(!publish)_preview=null;});
    try{
      final result=await widget.request(publish?'import-publish':'import-preview',{
        'csv':_csv.text,if(publish)'previewHash':fingerprint,
      });
      if(!mounted)return;
      if(publish){
        if(result['published']!=true)throw const FormatException();
        Navigator.of(context).pop(true);
      }else{
        if(result['published']!=false||result['previewHash'] is! String)throw const FormatException();
        setState(()=>_preview=result);
      }
    }catch(e){if(mounted)setState((){_preview=null;_failure=_error(e);});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _confirm()async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Công bố lịch thi đã xem trước?','Publish previewed exams?')),
      content:Text('${_preview?['count']} ${_t('lịch thi','exams')}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Hủy','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Công bố','Publish')))]));
    if(mounted&&ok==true)await _run(true);
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Nhập lịch thi','Import exams'))),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:820),
      child:ListView(padding:const EdgeInsets.all(16),children:[
        V2Notice(message:_t('Tối đa 100 lịch thi mỗi file. Dùng mã buổi nguồn đã xác nhận (lessonId/sessionId), mã lịch thi duy nhất (examKey), thời gian ISO 8601 có múi giờ. Hình thức: in_person, online hoặc other. Không nhập danh sách sinh viên.',
          'Up to 100 exams per file. Use confirmed source lesson ID (lessonId/sessionId), unique examKey, times in ISO 8601 with offset. Mode: in_person, online or other. Do not include student rosters.')),
        V2Panel(child:SelectableText(header)),
        OutlinedButton.icon(onPressed:_busy?null:_pick,icon:const Icon(Icons.upload_file),label:Text(_t('Chọn CSV/TSV','Choose CSV/TSV'))),
        TextField(controller:_csv,enabled:!_busy,minLines:4,maxLines:8,
          onChanged:(_)=>setState(()=>_preview=null),decoration:InputDecoration(labelText:_t('Nội dung file','File contents'))),
        if(_failure!=null)V2Notice(message:_failure!,tone:V2NoticeTone.danger),
        if(_busy)const LinearProgressIndicator(),
        FilledButton(onPressed:_busy?null:()=>_run(false),child:Text(_t('Xem trước','Preview'))),
        if(_preview!=null)...[
          Text('${_preview!['count']} ${_t('lịch thi đã xác thực','verified exams')}'),
          for(final row in _preview!['items'] as List)V2Panel(padding:const EdgeInsets.all(6),child:ListTile(
            title:Text('${row['title']} · ${row['sectionCode']}'),
            subtitle:Text('${_range(_local(row['startAt'] as String,widget.zone),_local(row['endAt'] as String,widget.zone),widget.zone)} · ${row['room']} · ${row['studentCount']} SV'))),
          FilledButton.icon(onPressed:_busy?null:_confirm,icon:const Icon(Icons.publish),label:Text(_t('Xác nhận công bố','Confirm publication'))),
        ],
      ]),
    ))),
  );
}
