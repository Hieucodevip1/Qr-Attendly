import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String _t(String vi,String en) => Get.locale?.languageCode == 'vi' ? vi : en;

class AcademicAssistantPage extends StatefulWidget {
  final AcademicAssistantService service;
  final String schoolName;
  const AcademicAssistantPage({super.key,required this.service,required this.schoolName});
  @override
  State<AcademicAssistantPage> createState()=>_AcademicAssistantPageState();
}

class _AcademicAssistantPageState extends State<AcademicAssistantPage> {
  final _question=TextEditingController();
  final _course=TextEditingController();
  AnalyticsTermCatalog? _catalog;
  List<AnalyticsTerm> get _terms=>_catalog?.ordered??const [];
  AnalyticsTerm? _term;
  AcademicAnswer? _answer;
  bool _loadingTerms=false,_asking=false,_manualTerm=false;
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
      _catalog=null;_term=null;_answer=null;_termError=null;_scanned=0;
      _loadingTerms=false;_asking=false;_manualTerm=false;_question.clear();_course.clear();
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_loadTerms();});
    }
  }
  @override
  void dispose(){_generation++;_question.dispose();_course.dispose();super.dispose();}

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
    setState((){_loadingTerms=true;_termError=null;_answer=null;});
    try{
      final result=await service.catalog(previous:more?_catalog:null,active:active);
      if(active())setState((){
        _catalog=result;
        _term=result.terms[priorKey]??result.recommended;
      });
    }catch(e){
      if(active())setState((){_catalog=null;_term=null;_termError=_failure(e);});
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
        setState(()=>_answer=AcademicAnswer('',_t(
          'Không xác định chắc chắn học kỳ trước. Hãy chọn kỳ cần xem trong danh sách rồi hỏi số buổi vắng hoặc tỷ lệ điểm danh.',
          'The previous term cannot be determined reliably. Select the term in the list, then ask about absences or attendance rate.'),available:false));
        return;
      }
      final label='${resolvedTerm.semester} ${resolvedTerm.academicYear.isEmpty?resolvedTerm.legacyYear:resolvedTerm.academicYear}';
      resolvedQuestion=question.replaceAll(academicPreviousTermPhrase,label);
    }
    FocusScope.of(context).unfocus();
    final vi=Get.locale?.languageCode=='vi',generation=++_generation,service=widget.service;
    bool active()=>mounted&&generation==_generation;
    setState((){_asking=true;_answer=null;_scanned=0;if(resolvedTerm!=null){_term=resolvedTerm;_manualTerm=true;}});
    try{
      final answer=await service.answer(question:resolvedQuestion,term:_term,course:_course.text.trim(),
        vi:vi,active:active,catalogVersion:_catalog?.meta?.version,
        reportProgress:(n){if(active())setState(()=>_scanned=n);});
      if(active())setState(()=>_answer=answer);
    }catch(e){
      if(active())setState((){
        _answer=AcademicAnswer('',_failure(e),available:false);
        if(e is FormatException||e is QrApiException&&(e.code=='ANALYTICS_CHANGED'||e.status==403||e.status==401)){
          _catalog=null;_term=null;_termError=_failure(e);
        }
      });
    }finally{if(active())setState(()=>_asking=false);}
  }

  void _cancel(){
    _generation++;
    setState((){_asking=false;_scanned=0;_answer=null;});
  }

  @override
  Widget build(BuildContext context){
    final color=Theme.of(context).colorScheme;
    final busy=_loadingTerms||_asking;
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
    return Scaffold(appBar:AppBar(title:Text(_t('Trợ lý học tập','Academic assistant'))),
      body:SafeArea(child:Center(child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:700),
        child:ListView(padding:const EdgeInsets.all(20),children:[
          Text(widget.schoolName,style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:6),
          Text(widget.service.role=='student'?
            _t('Chỉ trả lời dữ liệu của bạn trong trường đang chọn.','Answers use only your records in the selected school.'):
            _t('Chỉ thống kê tổng hợp các lớp bạn phụ trách trong trường đang chọn.','Answers aggregate only your assigned classes in the selected school.')),
          const SizedBox(height:16),
          Row(children:[
            Expanded(child:DropdownButtonFormField<String>(
              key:ValueKey(_term?.key),
              initialValue:_term?.key,isExpanded:true,
              decoration:InputDecoration(labelText:_t('Học kỳ','Term')),
              items:_terms.map((term)=>DropdownMenuItem(value:term.key,
                child:Text('${term.semester} · ${term.academicYear.isEmpty?term.legacyYear:term.academicYear}',
                  overflow:TextOverflow.ellipsis))).toList(),
              onChanged:busy||_terms.isEmpty?null:(value){
                if(value!=null)setState((){_term=_terms.singleWhere((term)=>term.key==value);_answer=null;_manualTerm=true;});
              },
            )),
            IconButton(onPressed:busy?null:_loadTerms,tooltip:_t('Tải lại học kỳ','Reload terms'),
              icon:const Icon(Icons.refresh)),
          ]),
          Padding(padding:const EdgeInsets.only(top:8),
            child:Text(_termHint(),key:const Key('academic-term-status'))),
          if(_catalog?.complete==false)TextButton(onPressed:busy?null:()=>_loadTerms(more:true),
            child:Text(_t('Tải thêm học kỳ cũ','Load older terms'))),
          const SizedBox(height:12),
          TextField(controller:_course,enabled:!busy,maxLength:100,
            onChanged:(_)=>setState(()=>_answer=null),
            decoration:InputDecoration(labelText:_t('Tên/mã môn cho câu hỏi điểm danh (tùy chọn)','Course for attendance questions (optional)'))),
          const SizedBox(height:8),
          TextField(key:const Key('academic-assistant-question'),controller:_question,enabled:!busy,
            maxLength:180,maxLines:2,onChanged:(_)=>setState(()=>_answer=null),decoration:InputDecoration(
              labelText:_t('Hỏi về điểm danh hoặc lịch học','Ask about attendance or timetable'),
              border:const OutlineInputBorder())),
          const SizedBox(height:6),
          FilledButton.icon(key:const Key('academic-assistant-ask'),onPressed:busy?null:()=>_ask(),
            icon:const Icon(Icons.send_rounded),label:Text(_t('Hỏi trợ lý','Ask assistant'))),
          const SizedBox(height:12),
          Wrap(spacing:8,runSpacing:6,children:[
            for(final q in suggestions) ActionChip(label:Text(q),onPressed:busy?null:()=>_ask(q)),
          ]),
          if(busy)const Padding(padding:EdgeInsets.symmetric(vertical:16),child:LinearProgressIndicator()),
          if(_asking)...[
            if(_scanned>0)Text(_t('Đã đọc $_scanned buổi, đang tổng hợp…','Scanned $_scanned occurrences, aggregating…')),
            TextButton(onPressed:_cancel,child:Text(_t('Dừng','Stop'))),
          ],
          if(_answer!=null)Card(child:Padding(padding:const EdgeInsets.all(16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[Icon(Icons.support_agent_rounded,color:color.primary),const SizedBox(width:8),
                Expanded(child:Text(_t('Trả lời','Answer'),style:Theme.of(context).textTheme.titleMedium))]),
              if(_answer!.scope.isNotEmpty)Padding(padding:const EdgeInsets.only(top:10),
                child:Text(_answer!.scope,style:Theme.of(context).textTheme.bodySmall)),
              const SizedBox(height:8),Text(_answer!.message),
            ]))),
          const SizedBox(height:12),
          Text(_t('Trợ lý chỉ đọc, không sửa điểm danh hoặc thời khóa biểu. Kết quả lấy từ API khi bạn gửi câu hỏi.',
            'Read-only assistant. It cannot edit attendance or the timetable. Answers are retrieved when you ask.'),
            style:Theme.of(context).textTheme.bodySmall),
        ]),
      ))),
    );
  }
}
