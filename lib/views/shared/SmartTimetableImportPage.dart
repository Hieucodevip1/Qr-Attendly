import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/models/IndependentTerm.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/utils/smart_timetable_file.dart';
import 'package:qr_attendly/views/shared/TimetableDocumentReviewPage.dart';

DateTime _vnNow()=>DateTime.now().toUtc().add(const Duration(hours:7));
DateTime _nextMonday(){
  final n=_vnNow();
  return DateTime.utc(n.year,n.month,n.day).add(Duration(days:8-n.weekday));
}
String _date(DateTime d)=>DateFormat('yyyy-MM-dd').format(d);
String _year(){
  final n=_vnNow(),year=n.month>=8?n.year:n.year-1;
  return '$year-${year+1}';
}
String _local(String iso)=>DateFormat('EEE dd/MM/yyyy HH:mm').format(DateTime.parse(iso).toUtc().add(const Duration(hours:7)));

class SmartTimetableImportPage extends StatefulWidget{
  final String uid,initialSchool;
  final IndependentTerm? initialTerm;
  const SmartTimetableImportPage({super.key,required this.uid,this.initialSchool='',this.initialTerm});
  @override
  State<SmartTimetableImportPage> createState()=>_SmartTimetableImportPageState();
}
class _SmartTimetableImportPageState extends State<SmartTimetableImportPage>{
  final _csv=TextEditingController(text:smartHeader.join(','));
  bool _busy=false,_failed=false;
  String? _message;
  Map<String,dynamic>? _preview;
  String get _sample{
    final term=widget.initialTerm;
    final monday=term?.startAt.toUtc().add(const Duration(hours:7))??_nextMonday();
    final year=term?.academicYear??_year(),sem=term?.semester??'2',weeks=term?.weeks??15;
    final school=term?.schoolName??widget.initialSchool;
    final first=term==null?monday.add(const Duration(days:3)):_nextMonday();
    final repeats=term==null?weeks:1;
    return [smartHeader.join(','),
      smartCsvRow([school,year,sem,term?.courseCode??'XSTK101',term?.sectionCode??'XSTK01',term?.title??'Xác suất thống kê',
        _date(monday),weeks,_date(first),'07:00','09:00','A101',repeats,1]),
      if(term==null)smartCsvRow([school,year,sem,'XSTK101','XSTK01','Xác suất thống kê',
        _date(monday),weeks,_date(monday.add(const Duration(days:4))),'13:00','15:00','B203',repeats,1]),
    ].join('\n');
  }
  @override
  void dispose(){_csv.dispose();super.dispose();}
  void _replace(String csv)=>setState((){_csv.text=csv;_preview=null;_message=null;_failed=false;});
  Future<void> _pick()async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final picked=await FilePicker.pickFiles(type:FileType.custom,allowedExtensions:['xlsx','csv','tsv','txt'],withData:true);
      if(picked==null||!mounted)return;
      final file=picked.files.single,bytes=file.bytes;
      if(bytes==null)throw const FormatException('File unavailable.');
      final xlsx=file.extension?.toLowerCase()=='xlsx';
      if(file.size>(xlsx?2*1024*1024:128*1024))throw const FormatException('File too large.');
      final csv=xlsx?smartXlsxToCsv(bytes):utf8.decode(bytes);
      if(mounted)_replace(csv);
    }catch(e){if(mounted)setState((){_failed=true;_message='smartFileError'.tr;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _document()async{
    final reviewed=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const TimetableDocumentReviewPage()));
    if(mounted&&reviewed!=null)await _printed(reviewed:reviewed);
  }
  Future<void> _printed({String? reviewed})async{
    final result=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>PrintedTimetablePage(
      initialSchool:widget.initialSchool,initialTerm:widget.initialTerm,initialText:reviewed??'',documentMode:reviewed!=null)));
    if(mounted&&result!=null)_replace(result);
  }
  Future<void> _run(String action)async{
    if(_busy)return;
    final original=_csv.text;
    final hash=_preview?['previewHash'];
    if(action=='publish'&&hash is! String)return;
    setState((){_busy=true;_message=null;_failed=false;if(action=='preview')_preview=null;});
    final client=attendanceClient(widget.uid);
    try{
      final result=await client.smartTimetable(action:action,csv:original,previewHash:action=='publish'?hash as String:null);
      requireAttendanceAccount(widget.uid);
      if(!mounted)return;
      setState((){
        _preview=result;
        if(action=='publish')_message='smartPublished'.trParams({'classes':'${result['newClasses']}','lessons':'${result['additions']}'});
      });
    }catch(e){
      if(mounted)setState((){
        _failed=true;_message=e is QrApiException&&e.message!=null?e.message:'workspaceActionFailed'.tr;
        if(e is QrApiException&&e.code=='PREVIEW_CHANGED')_preview=null;
      });
    }finally{client.close();if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _confirm()async{
    final data=_preview;
    if(data==null||data['published']==true||(data['additions'] as int? ?? 0)==0)return;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('smartConfirmPublish'.tr),
      content:Text('smartConfirmHint'.trParams({'classes':'${data['newClasses']}','lessons':'${data['additions']}'})),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('smartPublish'.tr))]));
    if(mounted&&yes==true)await _run('publish');
  }
  Widget _previewCard(Map data)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('smartPreviewSummary'.trParams({'classes':'${data['newClasses']}','lessons':'${data['additions']}',
        'skipped':'${data['skipped']}','past':'${data['pastSkipped']??0}'}),style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),Text('smartAllTimesVietnam'.tr),
      for(final c in data['classes'] as List)
        ExpansionTile(key:ValueKey(c['classId']),initiallyExpanded:true,
          title:Text('${c['title']} · ${c['sectionCode']}'),
          subtitle:Text('${c['schoolName']} · ${c['academicYear']} · ${'ttSemester'.tr} ${c['semester']}\n${('smartAction_'+c['action'].toString()).tr} · ${c['newCount']} ${'smartNewLessons'.tr} · ${c['existingCount']} ${'smartExistingLessons'.tr}'),
          children:[for(final l in c['lessons'] as List)
            ListTile(dense:true,leading:Icon(l['existing']==true||l['pastSkipped']==true?Icons.history:Icons.calendar_today_outlined),
              title:Text('${_local(l['startAt'] as String)} – ${DateFormat('HH:mm').format(DateTime.parse(l['endAt'] as String).toUtc().add(const Duration(hours:7)))}'),
              subtitle:Text('${'ttAcademicWeek'.tr} ${l['academicWeek']} · ${l['room']}${l['existing']==true?' · ${'smartExistingLessons'.tr}':l['pastSkipped']==true?' · ${'smartPastSkipped'.tr}':''}'))]),
    ])));
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text('smartImportTitle'.tr)),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        Text('smartImportIntro'.tr),const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:_busy?null:_pick,icon:const Icon(Icons.upload_file),label:Text('smartChooseFile'.tr)),
          OutlinedButton.icon(onPressed:_busy?null:()=>_printed(),icon:const Icon(Icons.content_paste),label:Text('smartPrintedText'.tr)),
          OutlinedButton.icon(onPressed:_busy?null:_document,icon:const Icon(Icons.document_scanner_outlined),label:Text('documentImport'.tr)),
          OutlinedButton.icon(onPressed:_busy?null:()=>_replace(_sample),icon:const Icon(Icons.table_chart_outlined),label:Text('smartExample'.tr)),
          TextButton.icon(onPressed:_busy?null:()async{await Clipboard.setData(ClipboardData(text:_sample));
            if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('smartCopiedTemplate'.tr)));},
            icon:const Icon(Icons.copy),label:Text('smartCopyTemplate'.tr)),
        ]),
        const SizedBox(height:12),
        TextField(controller:_csv,enabled:!_busy,minLines:5,maxLines:12,autocorrect:false,enableSuggestions:false,
          onChanged:(_)=>setState((){_preview=null;_message=null;}),
          decoration:InputDecoration(labelText:'smartCsvInput'.tr,border:const OutlineInputBorder())),
        const SizedBox(height:12),
        FilledButton(onPressed:_busy?null:()=>_run('preview'),child:Text('smartPreview'.tr)),
        if(_busy)const LinearProgressIndicator(),
        if(_message!=null)Padding(padding:const EdgeInsets.all(8),child:Text(_message!,
          style:TextStyle(color:_failed?Theme.of(context).colorScheme.error:Colors.green.shade700))),
        if(_preview!=null)...[
          _previewCard(_preview!),
          if(_preview!['published']!=true&&(_preview!['additions'] as int? ?? 0)>0)
            FilledButton.icon(onPressed:_busy?null:_confirm,icon:const Icon(Icons.check),label:Text('smartPublish'.tr)),
          if(_preview!['published']==true)
            OutlinedButton(onPressed:()=>Navigator.pop(context,true),child:Text('smartReturnClasses'.tr)),
        ],
      ]))))));
}

class PrintedTimetablePage extends StatefulWidget{
  final String initialSchool,initialText;
  final IndependentTerm? initialTerm;
  final bool documentMode,official;
  const PrintedTimetablePage({super.key,required this.initialSchool,this.initialText='',this.initialTerm,
    this.documentMode=false,this.official=false});
  @override
  State<PrintedTimetablePage> createState()=>_PrintedTimetablePageState();
}
class _PrintedTimetablePageState extends State<PrintedTimetablePage>{
  late final _school=TextEditingController(text:widget.initialSchool);
  late final _yearInput=TextEditingController(text:widget.initialTerm?.academicYear??(widget.documentMode?'':_year())),
    _semester=TextEditingController(text:widget.initialTerm?.semester??(widget.documentMode?'':'2')),
    _termStart=TextEditingController(text:widget.initialTerm==null?(widget.documentMode?'':_date(_nextMonday())):
      _date(widget.initialTerm!.startAt.toUtc().add(const Duration(hours:7)))),
    _weeks=TextEditingController(text:widget.initialTerm?.weeks.toString()??(widget.documentMode?'':'19')),
    _raw=TextEditingController(text:widget.initialText);
  final _filter=TextEditingController(),_section=TextEditingController(),_teacher=TextEditingController(),
    _students=TextEditingController(),_fromWeek=TextEditingController(),_toWeek=TextEditingController(),
    _periods=TextEditingController(text:Timetable.slots.map((p)=>'${p.period}=${p.start}-${p.end}').join('\n'));
  bool _confirmed=false;
  String? _error;
  @override
  void dispose(){for(final c in [_school,_yearInput,_semester,_termStart,_weeks,_filter,_raw,_periods,_section,_teacher,_students,_fromWeek,_toWeek]){c.dispose();}super.dispose();}
  Widget _input(TextEditingController controller,String key,{int lines=1})=>Padding(padding:const EdgeInsets.only(bottom:10),child:
    TextField(controller:controller,minLines:lines,maxLines:lines,onChanged:(_)=>setState((){_confirmed=false;_error=null;}),
      decoration:InputDecoration(labelText:key.tr,border:const OutlineInputBorder())));
  void _convert(){
    try{
      final school=_school.text.trim(),year=_yearInput.text.trim(),semester=_semester.text.trim(),term=_termStart.text.trim(),
        weeks=int.parse(_weeks.text.trim());
      String csv;
      if(widget.documentMode||widget.official){
        if(school.isEmpty||!RegExp(r'^20\d\d-20\d\d$').hasMatch(year)||!['1','2','3'].contains(semester)||
          (widget.official&&_section.text.trim().isEmpty))throw const FormatException('Check school, year, semester (1/2/3), and exact section.');
        final rows=parseReviewedDocumentTimetable(text:_raw.text,termStart:term,termWeeks:weeks,periodMap:_periods.text,
          lecturerFilter:_filter.text,sectionFilter:widget.official?_section.text:'');
        csv=widget.official?reviewedDocumentToOfficialCsv(rows:rows,academicYear:year,semester:semester,
          termStart:term,termWeeks:weeks,lecturerUid:_teacher.text.trim(),studentUids:_students.text.split(RegExp(r'[|,\s]+')).where((s)=>s.isNotEmpty).toList(),
          fromWeek:int.parse(_fromWeek.text.trim()),toWeek:int.parse(_toWeek.text.trim())):
          reviewedDocumentToSmartCsv(rows:rows,schoolName:school,academicYear:year,semester:semester,termStart:term,termWeeks:weeks);
      }else{
        csv=printedTimetableToCsv(text:_raw.text,schoolName:school,academicYear:year,semester:semester,termStart:term,
          termWeeks:weeks,periodMap:_periods.text,lecturerFilter:_filter.text);
      }
      Navigator.pop(context,csv);
    }catch(e){setState(()=>_error=e is FormatException&&e.message.toString().isNotEmpty?e.message.toString():'smartFileError'.tr);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('smartPrintedText'.tr)),body:SafeArea(child:
    ListView(padding:const EdgeInsets.all(20),children:[
      Text((widget.documentMode||widget.official?'documentStrictHint':'smartPrintedHint').tr),const SizedBox(height:12),
      if(widget.official)Text(widget.initialSchool)else _input(_school,'independentSchool'),_input(_yearInput,'ttAcademicYear'),_input(_semester,'ttSemester'),
      _input(_termStart,'smartTermMonday'),_input(_weeks,'independentWeeks'),_input(_filter,'smartLecturerFilter'),
      if(widget.official)...[
        Text('documentOfficialAssignment'.tr),
        _input(_section,'documentSection'),_input(_teacher,'documentLecturerUid'),_input(_students,'documentStudentUids',lines:3),
        _input(_fromWeek,'documentFromWeek'),_input(_toWeek,'documentToWeek'),
      ],
      _input(_periods,'smartPeriodMap',lines:8),_input(_raw,'smartPrintedPaste',lines:7),
      CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v??false),title:Text((widget.documentMode||widget.official?'documentConfirmRanges':'smartConfirmPeriods').tr)),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      FilledButton(onPressed:_confirmed?_convert:null,child:Text('smartConvert'.tr)),
    ])));
}
