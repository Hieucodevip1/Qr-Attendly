import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/V2AccountSettingsPages.dart';
import 'package:qr_attendly/views/shared/QiriFace.dart';
import 'package:qr_attendly/views/shared/QiriBubble.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/PortalAssistant.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/views/shared/OperationsStatusPage.dart';

String get portalAssistantTitle=>profileText('Trợ lý QIRI','QIRI assistant');

class PortalAssistantPage extends StatefulWidget{
  final String uid,schoolId,schoolName;
  final bool platform;
  final Widget? settingsNavigationBar;
  final bool qiriEnabled;
  final ValueChanged<bool>? onQiriChanged;
  final VoidCallback? onResetPosition;
  const PortalAssistantPage({super.key,required this.uid,this.schoolId='',this.schoolName='',this.platform=false,
    this.qiriEnabled=true,this.onQiriChanged,this.onResetPosition,this.settingsNavigationBar});
  @override
  State<PortalAssistantPage> createState()=>_PortalAssistantPageState();
}
class _PortalAssistantPageState extends State<PortalAssistantPage>{
  final _question=TextEditingController();
  final _terms=<String,AnalyticsTerm>{};
  QrApiClient? _client;
  String? _selected,_termCursor,_answer,_asked;
  final _history=<({String question,String answer})>[];
  late bool _enabled=widget.qiriEnabled;
  String get _role=>widget.platform?'platform_admin':'school_admin';
  void _settings()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>V2QiriSettingsPage(bottomNavigationBar:widget.settingsNavigationBar,
    enabled:_enabled,onChanged:(v){setState(()=>_enabled=v);widget.onQiriChanged?.call(v);},
    onResetPosition:widget.onResetPosition,terms:{for(final e in _terms.entries)e.key:_termText(e.value)},
    selectedTerm:_selected,onTermChanged:(v){setState((){_selected=v;_report=null;_answer=null;_asked=null;});
      QiriPreferences.saveTerm(widget.uid,widget.schoolId,_role,v);},
    onClearHistory:()=>setState((){_history.clear();_answer=null;_asked=null;_report=null;}),
    onRefreshTerms:widget.platform?null:_loadTerms)));

  AnalyticsReport? _report;
  PortalIntent _intent=PortalIntent.unsupported;
  bool _busy=false;
  String get _scope=>widget.platform?profileText('Toàn hệ thống (chỉ số tổng hợp)','Platform (aggregate metrics)'):widget.schoolName;
  QrApiClient get _api=>_client??=attendanceClient(widget.uid);
  String _fmt(DateTime d)=>DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());

  @override
  void initState(){super.initState();if(!widget.platform)_loadTerms();}
  @override
  void dispose(){_client?.close();_question.dispose();super.dispose();}
  Future<Map<String,dynamic>> _school(String action,Map<String,dynamic> data)async{
    requireAttendanceAccount(widget.uid);
    final r=await _api.attendanceAnalytics(schoolId:widget.schoolId,role:'school_admin',action:action,data:data);
    requireAttendanceAccount(widget.uid);return r;
  }
  Future<void> _loadTerms({bool more=false})async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final result=AnalyticsCatalog.fromJson(await _school('terms',{if(more&&_termCursor!=null)'cursor':_termCursor!}),widget.schoolId,'school_admin');
      if(!mounted)return;
      setState((){
        if(!more){_terms.clear();_report=null;_selected=null;}
        for(final t in result.terms){_terms[t.key]=t;}
        _termCursor=result.nextCursor;
        final saved=QiriPreferences.term(widget.uid,widget.schoolId,_role);
        _selected??=_terms.containsKey(saved)?saved:(_terms.isEmpty?null:_terms.keys.first);
      });
    }catch(_){if(mounted)setState(()=>_answer=profileText('Không đọc được học kỳ. Hãy tải lại.','Unable to read terms. Refresh.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  String _termText(AnalyticsTerm t)=>'${t.semester} · ${t.academicYear.isEmpty?t.legacyYear:t.academicYear}';
  String _schoolAnswer(AnalyticsReport r,PortalIntent intent){
    if(!r.complete)return profileText(
      'Đã xử lý ${r.scanned} buổi. Dữ liệu chưa đầy đủ nên chưa kết luận tổng số hoặc tỷ lệ toàn trường. Chọn đọc tiếp.',
      'Processed ${r.scanned} occurrences. Data is incomplete; no total or school-wide rate is claimed. Continue reading.');
    if(r.meta?.source=='unconfigured')return profileText('Trường chưa có nguồn lịch được cấu hình.','No configured timetable source.');
    if(r.totals.unavailable>0)return profileText('Có ${r.totals.unavailable} buổi chưa thể xác minh. Mở thống kê để kiểm tra trước khi kết luận.',
      '${r.totals.unavailable} occurrences could not be verified. Review the report before drawing a conclusion.');
    final t=r.totals,c=t.counts,m=r.meta!;
    String result;
    switch(intent){
      case PortalIntent.attendance:
        result=profileText('Chuyên cần: ${t.rate==null?'Chưa đủ dữ liệu':'${t.rate}%'} trên ${t.counted} lượt sinh viên-buổi đã tính.',
          'Attendance: ${t.rate==null?'No counted evidence':'${t.rate}%'} across ${t.counted} counted student-occurrences.');
        break;
      case PortalIntent.absences:
        result=profileText('Vắng: ${c['absent']} lượt; có phép: ${c['excused']} lượt; chưa ghi nhận: ${c['unrecorded']} lượt; chờ kết quả: ${c['pending']} lượt.',
          'Absences: ${c['absent']}; excused: ${c['excused']}; unrecorded: ${c['unrecorded']}; pending: ${c['pending']} student-occurrences.');
        break;
      case PortalIntent.risks:
        final groups=r.groups.values.where((g)=>g.sectionCode.isNotEmpty&&g.totals.warning(m.warningPercent,m.minCounted)).toList();
        final list=groups.take(10).map((g)=>'• ${g.title} · ${g.sectionCode}: ${g.totals.rate}%').join('\n');
        result=profileText('${groups.length} lớp học phần dưới ngưỡng ${m.warningPercent}% (ít nhất ${m.minCounted} lượt đã tính). Đây là chỉ số tập thể, không phải quyết định kỷ luật.',
          '${groups.length} sections below ${m.warningPercent}% (minimum ${m.minCounted} counted results). Aggregate indicator, not a disciplinary decision.')+
          (list.isEmpty?'':'\n$list');
        break;
      case PortalIntent.lessonChanges:
        result=profileText('Buổi đã hủy: ${t.cancelled}. Buổi học bù: ${t.makeups}.','Cancelled occurrences: ${t.cancelled}. Makeup occurrences: ${t.makeups}.');
        break;
      default:return profileText('Chọn câu hỏi hỗ trợ.','Choose a supported question.');
    }
    return '${_termText(r.term)}\n$result\n${profileText('Dữ liệu báo cáo','Report data')}: ${_fmt(m.generatedAt)}';
  }
  Future<void> _platform(PortalIntent intent)async{
    requireAttendanceAccount(widget.uid);
    if(intent==PortalIntent.operations){
      final data=await _api.operationsStatus();requireAttendanceAccount(widget.uid);
      final items=data['items'];
      if(items is! List||items.length>50||items.any((i)=>i is! Map||i['status'] is! String))throw const FormatException();
      final problematic=items.where((i)=>['error','stale','degraded'].contains(i['status'])).toList();
      final unknown=items.where((i)=>i['status']=='unknown').length;
      _answer=profileText('Có ${problematic.length} tác vụ nền cần kiểm tra; ${unknown} chưa có dữ liệu trạng thái. Không phải cam kết uptime.',
        '${problematic.length} workers need review; ${unknown} have unknown status. This is not an uptime guarantee.')+
        (problematic.isEmpty?'':'\n'+problematic.map((i)=>'• ${i['id']}: ${i['status']}').join('\n'));
      return;
    }
    final r=PlatformAnalytics.fromJson(await _api.platformAnalytics());requireAttendanceAccount(widget.uid);
    final c=r.counts;
    _answer=intent==PortalIntent.schools?profileText('Trường đã đăng ký: ${c['registeredSchools']}; đang hoạt động: ${c['activeSchools']}.',
      'Registered schools: ${c['registeredSchools']}; active schools: ${c['activeSchools']}.'):
      profileText('Trong kỳ thống kê 30 ngày: ${c['scheduledOccurrences']} buổi đã lên lịch, ${c['qrRounds']} lượt mở QR, ${c['lessonChanges']} thay đổi lịch.',
      '30-day reporting window: ${c['scheduledOccurrences']} scheduled occurrences, ${c['qrRounds']} QR rounds, ${c['lessonChanges']} lesson changes.');
    _answer='$_answer\n${_fmt(r.from)} – ${_fmt(r.to)}';
  }
  Future<void> _ask(String question,{bool more=false})async{
    if(_busy)return;
    final intent=more?_intent:portalIntent(question,platform:widget.platform);
    if(!more){if(question.trim().isEmpty)return;
      setState((){
        if(_asked!=null&&_answer!=null){_history.add((question:_asked!,answer:_answer!));if(_history.length>50)_history.removeAt(0);}
        _asked=question;_question.clear();
      });
    }
    if(intent==PortalIntent.unsupported){
      setState(()=>_answer=profileText('Tôi chỉ hỗ trợ truy vấn dữ liệu đã được cấp quyền. Chọn câu hỏi gợi ý; không sửa dữ liệu hay truy cập hồ sơ riêng.','Only authorized read-only questions are supported. Choose a suggested question; no edits or private profile access.'));
      return;
    }
    if(!widget.platform&&_selected==null){
      setState(()=>_answer=profileText('Chọn học kỳ trước.','Select a term first.'));return;
    }
    setState((){_busy=true;_answer=null;_intent=intent;});
    try{
      if(widget.platform){await _platform(intent);}
      else{
        final term=_terms[_selected]!;
        final report=more&&_report?.term.key==term.key?_report!:AnalyticsReport(term);
        _report=report;
        // Sequential bounded batches, no parallel scans or background polling.
        for(var i=0;i<10&&!report.complete&&mounted;i++){
          final cursor=report.nextCursor;
          final response=await _school('report',{'term':term.toJson(),if(cursor!=null)'cursor':cursor,
            if(report.meta!=null)'version':report.meta!.version});
          report.append(AnalyticsPage.fromJson(response,widget.schoolId,'school_admin',term),requestedCursor:cursor);
        }
        _answer=_schoolAnswer(report,intent);
      }
    }catch(_){_report=null;_answer=profileText('Không thể xác minh dữ liệu hiện tại. Hãy thử lại.','Unable to verify current data. Retry.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  List<String> get _suggestions=>widget.platform?
    [profileText('Có bao nhiêu trường?','How many schools?'),profileText('Hoạt động QR 30 ngày','QR activity in 30 days'),profileText('Dịch vụ nào cần kiểm tra?','Which services need review?')]:
    [profileText('Tỷ lệ chuyên cần?','Attendance rate?'),profileText('Có bao nhiêu lượt vắng?','How many absences?'),
      profileText('Lớp nào có nguy cơ?','Which sections are at risk?'),profileText('Buổi nghỉ và học bù?','Cancelled and makeup lessons?')];
  Widget _bubble(BuildContext context,String text,{bool own=false}){
    final p=AuthPalette.of(context);
    return Padding(padding:const EdgeInsets.only(bottom:12),child:Row(mainAxisAlignment:own?MainAxisAlignment.end:MainAxisAlignment.start,
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        if(!own)...[const QiriFace(size:38),const SizedBox(width:8)],
        Flexible(child:V2Panel(child:Text(text,style:TextStyle(color:p.ink,height:1.45)))),
      ]));
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(backgroundColor:p.panel,title:Text(portalAssistantTitle),
      actions:[IconButton(key:const Key('portal-qiri-settings'),tooltip:profileText('Thiết lập QIRI','QIRI settings'),
        onPressed:_busy?null:_settings,icon:const Icon(Icons.settings_outlined))]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:Column(children:[
        Expanded(child:ListView(padding:const EdgeInsets.all(17),children:[
          Row(children:[const QiriFace(size:54),const SizedBox(width:12),Expanded(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('QIRI',style:TextStyle(color:p.ink,fontSize:22,fontWeight:FontWeight.w800)),
              Text(profileText('Trợ lý quản trị của bạn','Your management assistant'),style:TextStyle(color:p.muted)),
              Text(widget.platform?_scope:(_terms[_selected]==null?profileText('Chưa chọn học kỳ','No term selected'):_termText(_terms[_selected]!)),
                style:TextStyle(color:p.muted,fontWeight:FontWeight.w700,fontSize:12)),
            ]))]),
          const SizedBox(height:22),
          _bubble(context,widget.platform?profileText('Chào Quản trị viên! Tôi có thể giúp kiểm tra trường tích hợp, hoạt động QR và trạng thái dịch vụ.',
            'Hello Administrator! Ask about schools, QR activity and service status.'):
            profileText('Chào Đại diện trường! Tôi có thể giúp xem thống kê chuyên cần và lịch học trong phạm vi trường.',
            'Hello! Ask about school attendance and timetable statistics.')),
          if(!widget.platform&&_termCursor!=null)TextButton(onPressed:_busy?null:()=>_loadTerms(more:true),
            child:Text(profileText('Tải thêm học kỳ','Load more terms'))),
          Wrap(spacing:6,runSpacing:4,children:[for(final q in _suggestions)ActionChip(label:Text(q),
            backgroundColor:p.panel,side:BorderSide(color:p.border),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)),
            labelStyle:TextStyle(color:p.accent,fontSize:12),onPressed:_busy?null:()=>_ask(q))]),
          const SizedBox(height:12),
          for(final h in _history)...[_bubble(context,h.question,own:true),_bubble(context,h.answer)],
          if(_asked!=null)_bubble(context,_asked!,own:true),
          if(_busy)const LinearProgressIndicator(),
          if(_answer!=null)_bubble(context,_answer!),
          if(!_busy&&!widget.platform&&_report!=null&&!_report!.complete)
            OutlinedButton(onPressed:()=>_ask('',more:true),child:Text(profileText('Đọc tiếp dữ liệu','Continue reading'))),
          if(!_busy&&_answer!=null)TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>widget.platform?
            (_intent==PortalIntent.operations?OperationsStatusPage(uid:widget.uid):PlatformAnalyticsPage(uid:widget.uid)):
            AttendanceAnalyticsPage(uid:widget.uid,schoolId:widget.schoolId,schoolName:widget.schoolName,role:'school_admin'))),
            child:Text(profileText('Mở báo cáo nguồn','Open source report'))),
        ])),
        Container(color:p.panel,padding:const EdgeInsets.all(12),child:Row(children:[
          Expanded(child:TextField(controller:_question,enabled:!_busy,maxLength:300,onSubmitted:_busy?null:_ask,
            decoration:InputDecoration(counterText:'',hintText:profileText('Hỏi QIRI bất kỳ điều gì…','Ask QIRI anything…'),
              filled:true,fillColor:p.background,border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide(color:p.border))))),
          const SizedBox(width:8),FilledButton(onPressed:_busy?null:()=>_ask(_question.text),
            style:FilledButton.styleFrom(shape:const CircleBorder(),minimumSize:const Size(48,48),padding:EdgeInsets.zero),
            child:const Icon(Icons.send_outlined)),
        ])),
      ])))));
  }
}
