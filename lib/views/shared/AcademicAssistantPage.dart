import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String _t(String vi,String en) => Get.locale?.languageCode == 'vi' ? vi : en;

/// Kept in the dashboard's memory only; neither questions nor academic data
/// are persisted on the device. Scope includes account, school and role.
class AcademicConversation {
  AcademicConversation(this.uid,this.schoolId,this.role);
  final String uid,schoolId,role;
  final _messages=<({String question,AcademicAnswer answer})>[];
  bool matches(AcademicAssistantService service)=>uid==service.uid&&
    schoolId==service.schoolId&&role==service.role;
  void clear()=>_messages.clear();
  void add(String question,AcademicAnswer answer){
    _messages.add((question:question,answer:answer));
    if(_messages.length>50)_messages.removeAt(0);
  }
}

class AcademicAssistantPage extends StatefulWidget {
  final AcademicAssistantService service;
  final String schoolName;
  final AcademicConversation? conversation;
  const AcademicAssistantPage({super.key,required this.service,required this.schoolName,this.conversation});
  @override
  State<AcademicAssistantPage> createState()=>_AcademicAssistantPageState();
}

class _AcademicAssistantPageState extends State<AcademicAssistantPage> {
  final _question=TextEditingController();
  final _course=TextEditingController();
  AnalyticsTermCatalog? _catalog;
  List<AnalyticsTerm> get _terms=>_catalog?.ordered??const [];
  AnalyticsTerm? _term;
  late AcademicConversation _history=_conversation();
  AcademicConversation _conversation(){
    final service=widget.service,shared=widget.conversation;
    return shared!=null&&shared.matches(service)?shared:
      AcademicConversation(service.uid,service.schoolId,service.role);
  }
  final _scroll=ScrollController();
  String? _pending;
  AcademicAnswer? _notice;
  bool _loadingTerms=false,_asking=false,_manualTerm=false,_showFilters=false;
  String? _termError;
  int _generation=0,_scanned=0;

  @override
  void initState(){super.initState();_loadTerms();}
  @override
  void didUpdateWidget(covariant AcademicAssistantPage old){
    super.didUpdateWidget(old);
    if(old.service.uid!=widget.service.uid||old.service.schoolId!=widget.service.schoolId||
        old.service.role!=widget.service.role){
      _generation++;
      _history.clear();_history=_conversation();
      _catalog=null;_term=null;_pending=null;_notice=null;_termError=null;_scanned=0;
      _loadingTerms=false;_asking=false;_manualTerm=false;_showFilters=false;_question.clear();_course.clear();
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_loadTerms();});
    }
  }
  @override
  void dispose(){_generation++;_question.dispose();_course.dispose();_scroll.dispose();super.dispose();}

  String _failure(Object error){
    if(error is QrApiException){
      if(error.status==403||error.status==401||['MEMBERSHIP_REQUIRED','ACCOUNT_CHANGED','UNAUTHENTICATED'].contains(error.code))
        return _t('Phiên hoặc quyền truy cập đã thay đổi. Hãy đăng nhập lại hoặc kiểm tra quyền trường.',
          'Your session or access changed. Sign in again or check school access.');
      if(error.code=='ANALYTICS_CHANGED')return _t('Dữ liệu học kỳ vừa thay đổi. Hãy tải lại danh sách học kỳ.',
        'Term data changed. Reload the term catalog.');
    }
    if(error is FormatException)return _t('Danh sách hoặc dữ liệu học kỳ không nhất quán. Hãy tải lại.',
      'Term data is inconsistent. Reload the term catalog.');
    return _t('Chưa lấy được dữ liệu hiện tại. Không có số liệu nào được suy đoán. Hãy thử lại.',
      'Unable to retrieve current data. No count has been guessed. Try again.');
  }

  Future<void> _loadTerms({bool more=false})async{
    if(_loadingTerms||_asking||more&&(_catalog?.complete!=false))return;
    final generation=++_generation,service=widget.service,priorKey=_manualTerm?_term?.key:null;
    bool active()=>mounted&&generation==_generation;
    setState((){_loadingTerms=true;_termError=null;_notice=null;});
    try{
      final result=await service.catalog(previous:more?_catalog:null,active:active);
      if(active())setState((){
        _catalog=result;
        _term=result.terms[priorKey]??result.recommended;
      });
    }catch(e){
      if(active())setState((){_catalog=null;_term=null;_termError=_failure(e);if(_denied(e))_history.clear();});
    }finally{if(active())setState(()=>_loadingTerms=false);}
  }

  String _termHint(){
    if(_loadingTerms)return _t('Đang tải học kỳ…','Loading terms…');
    final catalog=_catalog,term=_term;
    if(_termError!=null)return _termError!;
    if(catalog?.meta?.source=='unconfigured')return _t('Trường chưa kết nối dữ liệu thời khóa biểu.','The school timetable is not configured.');
    if(catalog==null||catalog.terms.isEmpty)return catalog?.complete==false?
      _t('Chưa tìm thấy kỳ trên các trang đã tải. Tải thêm lịch sử.','No term found in these pages. Load more history.'):
      _t('Chưa có lịch học hoặc học kỳ được gán trong phạm vi của bạn.','No timetable or assigned term in your scope.');
    if(!catalog.complete)return _t('Danh mục còn trang cũ hơn; chưa xác nhận được học kỳ hiện tại.','More history is available; the current term is not yet confirmed.');
    if(term==null)return _t('Hãy chọn một học kỳ.','Choose a term.');
    final range=catalog.windows[term.key];
    final status=catalog.status(term);
    final label=switch(status){
      'current'=>_t('Kỳ hiện tại theo lịch','Current term by timetable'),
      'past'=>_t('Kỳ đã qua','Past term'),
      'future'=>_t('Kỳ sắp tới','Upcoming term'),
      'overlap'=>_t('Có nhiều kỳ trùng thời gian; kiểm tra kỳ đã chọn','Overlapping terms; check your selection'),
      _=>_t('Chưa có mốc thời gian để xác định kỳ hiện tại','Insufficient dates to identify the current term'),
    };
    return range==null?label:'$label · ${range.firstDay} – ${range.lastDay}';
  }

  bool _denied(Object e)=>e is QrApiException&&
    (e.status==403||e.status==401||const ['MEMBERSHIP_REQUIRED','ACCOUNT_CHANGED','UNAUTHENTICATED'].contains(e.code));

  void _toggleFilters(){
    setState(()=>_showFilters=!_showFilters);
    if(_showFilters)WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&_scroll.hasClients)_scroll.jumpTo(0);
    });
  }

  void _bottom(){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&_scroll.hasClients)_scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }
  void _reply(String question,AcademicAnswer answer){
    _history.add(question,answer);_pending=null;_notice=_catalog==null?answer:null;_bottom();
  }
  Future<void> _clearHistory()async{
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Xóa lịch sử QIRI?','Clear QIRI history?')),
      content:Text(_t('Các câu hỏi và câu trả lời trong phiên này sẽ bị xóa.','Questions and answers in this session will be removed.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Hủy','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Xóa','Delete')))]));
    if(mounted&&confirmed==true)setState((){_history.clear();_notice=null;});
  }
  Future<void> _ask([String? text])async{
    if(_asking||_loadingTerms)return;
    if(text!=null)_question.text=text;
    final question=_question.text.trim();
    if(question.isEmpty)return;
    var resolvedQuestion=question;
    AnalyticsTerm? resolvedTerm;
    if(academicPreviousTermPhrase.hasMatch(question)){
      resolvedTerm=_catalog?.previousTerm;
      if(resolvedTerm==null){
        setState(()=>_reply(question,AcademicAnswer('',_t(
          'Không xác định chắc chắn học kỳ trước. Hãy chọn kỳ cần xem trong danh sách rồi hỏi số buổi vắng hoặc tỷ lệ điểm danh.',
          'The previous term cannot be determined reliably. Select the term in the list, then ask about absences or attendance rate.'),available:false)));
        _question.clear();
        return;
      }
      final label='${resolvedTerm.semester} ${resolvedTerm.academicYear.isEmpty?resolvedTerm.legacyYear:resolvedTerm.academicYear}';
      resolvedQuestion=question.replaceAll(academicPreviousTermPhrase,label);
    }
    FocusScope.of(context).unfocus();
    final vi=Get.locale?.languageCode=='vi',generation=++_generation,service=widget.service;
    bool active()=>mounted&&generation==_generation;
    setState((){_showFilters=false;_asking=true;_pending=question;_notice=null;_question.clear();_scanned=0;if(resolvedTerm!=null){_term=resolvedTerm;_manualTerm=true;}});
    _bottom();
    try{
      final answer=await service.answer(question:resolvedQuestion,term:_term,course:_course.text.trim(),
        vi:vi,active:active,catalogVersion:_catalog?.meta?.version,
        reportProgress:(n){if(active())setState(()=>_scanned=n);});
      if(active())setState(()=>_reply(question,answer));
    }catch(e){
      if(active())setState((){
        if(_denied(e)){
          _history.clear();_pending=null;_notice=AcademicAnswer('',_failure(e),available:false);
        }else{_reply(question,AcademicAnswer('',_failure(e),available:false));}
        if(e is FormatException||_denied(e)||e is QrApiException&&e.code=='ANALYTICS_CHANGED'){
          _catalog=null;_term=null;_termError=_failure(e);_notice=AcademicAnswer('',_termError!,available:false);
        }
      });
    }finally{if(active())setState(()=>_asking=false);}
  }

  void _cancel(){
    _generation++;
    setState((){_asking=false;_scanned=0;_pending=null;});
  }

  @override
  Widget build(BuildContext context){
    final busy=_loadingTerms||_asking;
    final keyboard=MediaQuery.viewInsetsOf(context).bottom>0;
    final suggestions=[
      _t('Tôi vắng bao nhiêu buổi?','How many absences?'),
      _t('Tôi đi muộn bao nhiêu lần?','How often late?'),
      _t('Tỷ lệ điểm danh','Attendance rate'),
      _t('Hôm nay có bao nhiêu buổi học?','How many lessons today?'),
      _t('Lịch tuần này','This week’s schedule'),
    ];
    if(widget.service.role=='lecturer'){
      suggestions[0]=_t('Các lớp tôi có bao nhiêu lượt vắng?','How many absences in my assigned classes?');
      suggestions[1]=_t('Các lớp tôi có bao nhiêu lượt đi muộn?','How many late arrivals in my assigned classes?');
      suggestions[3]=_t('Hôm nay có bao nhiêu buổi dạy?','How many teaching lessons today?');
    }
    final p=V2Design.of(context);
    return Scaffold(backgroundColor:p.background,
      appBar:AppBar(backgroundColor:p.surface,titleSpacing:0,
        title:V2Heading(title:'QIRI',
          subtitle:_t('Trợ lý học tập','Academic assistant'),
          leading:const AuthQiriMark(small:true)),actions:[
      IconButton(key:const Key('qiri-filters'),
        tooltip:_t('Học kỳ, môn học và quyền riêng tư','Term, course and privacy'),
        onPressed:_toggleFilters,icon:Icon(_showFilters?Icons.close:Icons.tune)),
      IconButton(key:const Key('qiri-clear-history'),tooltip:_t('Xóa lịch sử','Clear history'),
        onPressed:busy||_history._messages.isEmpty?null:_clearHistory,icon:const Icon(Icons.delete_outline)),
    ]),
      body:SafeArea(child:Center(child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:720),
        child:Column(children:[
          if(!keyboard)
            Padding(padding:const EdgeInsets.fromLTRB(17,12,17,4),
              child:V2Panel(shadow:false,padding:const EdgeInsets.all(10),child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                Row(children:[
                  Icon(Icons.school_outlined,color:p.accent,size:18),
                  const SizedBox(width:7),
                  Expanded(child:Text(widget.schoolName,
                    style:TextStyle(color:p.ink,fontSize:12,fontWeight:FontWeight.w700))),
                  TextButton(onPressed:_toggleFilters,child:Text(_t('Đổi bộ lọc','Filters'))),
                ]),
                V2Badge(label:_term==null?_t('Chọn học kỳ','Choose term'):
                  '${_term!.semester} ${_term!.academicYear.isEmpty?_term!.legacyYear:_term!.academicYear}',
                  icon:Icons.calendar_today_outlined),
                if(_course.text.trim().isNotEmpty)...[
                  const SizedBox(height:5),V2Badge(label:_course.text.trim()),
                ],
                const SizedBox(height:6),
                Text(_termHint(),key:const Key('academic-term-status'),
                  style:TextStyle(color:_termError==null?p.muted:p.danger,fontSize:11,height:1.4)),
              ]))),
          Expanded(child:ListView(controller:_scroll,padding:const EdgeInsets.all(17),
            keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,children:[
            if(_showFilters)...[
              V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(_t('Ngữ cảnh và quyền riêng tư','Context and privacy'),
                  style:TextStyle(color:p.ink,fontSize:16,fontWeight:FontWeight.w700)),
                const SizedBox(height:8),
                Text(widget.service.role=='student'?
                  _t('Chỉ trả lời dữ liệu của bạn trong trường đang chọn.','Answers use only your records in the selected school.'):
                  _t('Chỉ thống kê tổng hợp các lớp bạn phụ trách trong trường đang chọn.','Answers aggregate only your assigned classes in the selected school.'),
                  style:TextStyle(color:p.muted,fontSize:13)),
                const SizedBox(height:14),
                Row(children:[
                  Expanded(child:DropdownButtonFormField<String>(
                    key:ValueKey(_term?.key),initialValue:_term?.key,isExpanded:true,
                    decoration:InputDecoration(labelText:_t('Học kỳ','Term')),
                    items:_terms.map((term)=>DropdownMenuItem(value:term.key,
                      child:Text('${term.semester} · ${term.academicYear.isEmpty?term.legacyYear:term.academicYear}',
                        overflow:TextOverflow.ellipsis))).toList(),
                    onChanged:busy||_terms.isEmpty?null:(value){
                      if(value!=null)setState((){_term=_terms.singleWhere((term)=>term.key==value);_manualTerm=true;});
                    },
                  )),
                  IconButton(onPressed:busy?null:_loadTerms,tooltip:_t('Tải lại học kỳ','Reload terms'),
                    icon:const Icon(Icons.refresh)),
                ]),
                if(_catalog?.complete==false)TextButton(onPressed:busy?null:()=>_loadTerms(more:true),
                  child:Text(_t('Tải thêm học kỳ cũ','Load older terms'))),
                const SizedBox(height:10),
                TextField(controller:_course,enabled:!busy,maxLength:100,onChanged:(_)=>setState((){}),
                  decoration:InputDecoration(labelText:_t('Tên/mã môn học (tùy chọn)','Course (optional)'))),
                Text(_t('Lịch sử chỉ lưu trong phiên trường này. QIRI chỉ đọc dữ liệu từ API; không sửa điểm danh hoặc lịch.',
                  'History stays in this school session. QIRI only reads API data; it cannot edit attendance or schedules.'),
                  style:TextStyle(color:p.muted,fontSize:12)),
                TextButton(onPressed:_toggleFilters,child:Text(_t('Đóng bộ lọc','Close filters'))),
              ])),
              const SizedBox(height:14),
            ],
            Row(children:[
              const AuthQiriMark(),
              const SizedBox(width:12),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(_t('Xin chào, tôi là QIRI!','Hello, I’m QIRI!'),
                  style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w700)),
                const SizedBox(height:3),
                Text(_t('Trợ lý học tập của bạn','Your academic assistant'),
                  style:TextStyle(color:p.muted,fontSize:12)),
              ])),
            ]),
            const SizedBox(height:12),
            _bubble(context,_t('Bạn có thể hỏi tôi về lịch học, số buổi vắng hoặc tỷ lệ điểm danh.',
              'Ask me about timetables, absences or attendance rates.'),showAvatar:false),
            const SizedBox(height:6),
            Wrap(spacing:6,runSpacing:4,children:[
              for(final q in suggestions) ActionChip(label:Text(q),
                backgroundColor:p.surface,side:BorderSide(color:p.line),
                shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),
                labelStyle:TextStyle(color:p.accent,fontSize:11,fontWeight:FontWeight.w600),
                onPressed:busy?null:()=>_ask(q)),
            ]),
            const SizedBox(height:15),
            if(_catalog!=null&&!_loadingTerms)for(final entry in _history._messages)...[
              _bubble(context,entry.question,own:true),
              _bubble(context,entry.answer.message,scope:entry.answer.scope),
            ],
            if(_pending!=null)_bubble(context,_pending!,own:true),
            if(_notice!=null&&_termError!=_notice!.message)_bubble(context,_notice!.message,scope:_notice!.scope),
            if(busy)const Padding(padding:EdgeInsets.symmetric(vertical:16),child:LinearProgressIndicator()),
            if(_asking)...[
              if(_scanned>0)Text(_t('Đã đọc $_scanned buổi, đang tổng hợp…','Scanned $_scanned occurrences, aggregating…'),
                style:TextStyle(color:p.muted,fontSize:12)),
              TextButton(onPressed:_cancel,child:Text(_t('Dừng','Stop'))),
            ],
          ])),
          Container(decoration:BoxDecoration(color:p.surface,
            border:Border(top:BorderSide(color:p.line))),
            padding:const EdgeInsets.fromLTRB(12,10,12,10),
            child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
              Expanded(child:TextField(
                key:const Key('academic-assistant-question'),controller:_question,enabled:!busy,
                maxLength:180,minLines:1,maxLines:keyboard?1:3,
                textInputAction:TextInputAction.send,onSubmitted:(_)=>_ask(),
                decoration:InputDecoration(
                  counterText:'',hintText:_t('Hỏi về điểm danh hoặc lịch học','Ask about attendance or timetable'),
                  filled:true,fillColor:p.background,
                  contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:13),
                  border:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide(color:p.line)),
                  enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide(color:p.line)),
                  focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide(color:p.accent)),
                ))),
              const SizedBox(width:7),
              Tooltip(message:_t('Hỏi QIRI','Ask QIRI'),
                child:FilledButton(key:const Key('academic-assistant-ask'),onPressed:busy?null:()=>_ask(),
                  style:FilledButton.styleFrom(shape:const CircleBorder(),
                    backgroundColor:V2Design.brand,minimumSize:const Size(48,48),padding:EdgeInsets.zero),
                  child:const Icon(Icons.send_rounded,size:20))),
            ])),
        ]),
      ))),
    );
  }

  Widget _bubble(BuildContext context,String message,{bool own=false,String scope='',bool showAvatar=true}) {
    final p=V2Design.of(context);
    return Padding(padding:const EdgeInsets.only(bottom:12),child:LayoutBuilder(builder:(context,bounds){
      final avatar=!own&&showAvatar;
      final maxWidth=(bounds.maxWidth*.86 - (avatar?38:0)).clamp(80.0,double.infinity).toDouble();
      return Row(mainAxisAlignment:own?MainAxisAlignment.end:MainAxisAlignment.start,
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(avatar)...[const AuthQiriMark(small:true),const SizedBox(width:6)],
          Flexible(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:maxWidth),
            child:Container(padding:const EdgeInsets.all(12),
              decoration:BoxDecoration(color:own?V2Design.brand:p.surface,
                border:Border.all(color:own?Colors.transparent:p.line),
                borderRadius:BorderRadius.only(
                  topLeft:Radius.circular(own?15:4),topRight:Radius.circular(own?4:15),
                  bottomLeft:const Radius.circular(15),bottomRight:const Radius.circular(15))),
              child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                if(scope.isNotEmpty)Padding(padding:const EdgeInsets.only(bottom:5),
                  child:Text(scope,style:TextStyle(color:p.muted,fontSize:11))),
                Text(message,style:TextStyle(color:own?Colors.white:p.ink,fontSize:13,height:1.55)),
              ])))),
        ]);
    }));
  }
}
