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
  List<AnalyticsTerm> _terms=const [];
  AnalyticsTerm? _term;
  AcademicAnswer? _answer;
  bool _loadingTerms=false,_asking=false,_termsFailed=false;

  @override
  void initState(){super.initState();_loadTerms();}
  @override
  void dispose(){_question.dispose();_course.dispose();super.dispose();}

  Future<void> _loadTerms()async{
    if(_loadingTerms||_asking)return;
    setState((){_loadingTerms=true;_termsFailed=false;_answer=null;});
    try{
      final result=await widget.service.terms();
      if(mounted)setState((){
        _terms=result;
        _term=result.isEmpty?null:result.first;
      });
    }catch(_){
      if(mounted)setState((){_terms=const [];_term=null;_termsFailed=true;});
    }finally{if(mounted)setState(()=>_loadingTerms=false);}
  }

  Future<void> _ask([String? text])async{
    if(_asking||_loadingTerms)return;
    if(text!=null)_question.text=text;
    final question=_question.text.trim();
    if(question.isEmpty)return;
    FocusScope.of(context).unfocus();
    final vi=Get.locale?.languageCode=='vi';
    setState((){_asking=true;_answer=null;});
    try{
      final answer=await widget.service.answer(question:question,term:_term,
        course:_course.text.trim(),vi:vi,active:()=>mounted);
      if(mounted)setState(()=>_answer=answer);
    }catch(error){
      if(mounted)setState(()=>_answer=AcademicAnswer('',error is QrApiException&&error.code=='ANALYTICS_BUSY'
        ?_t('Trợ lý đang quá tải. Vui lòng thử lại sau ít giây.','The assistant is busy. Try again in a few seconds.')
        :_t('Chưa lấy được dữ liệu hiện tại. Không có số liệu nào được suy đoán. Hãy thử lại.',
        'Unable to retrieve current data. No count has been guessed. Try again.'),available:false));
    }finally{if(mounted)setState(()=>_asking=false);}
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
                if(value!=null)setState((){_term=_terms.singleWhere((term)=>term.key==value);_answer=null;});
              },
            )),
            IconButton(onPressed:busy?null:_loadTerms,tooltip:_t('Tải lại học kỳ','Reload terms'),
              icon:const Icon(Icons.refresh)),
          ]),
          if(_termsFailed||(!_loadingTerms&&_terms.isEmpty))Padding(
            padding:const EdgeInsets.only(top:8),
            child:Text(_t('Chưa có danh sách học kỳ. Bạn vẫn có thể hỏi lịch hiện tại.','Terms are unavailable. You can still ask about the current timetable.'))),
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
