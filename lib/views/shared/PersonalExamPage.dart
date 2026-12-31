import 'dart:math';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
String get personalExamTitle=>_t('Lịch thi cá nhân','Personal exam calendar');
String _format(DateTime date)=>DateFormat('dd/MM/yyyy HH:mm').format(date);
String _instant(DateTime date)=>DateTime(date.year,date.month,date.day,date.hour,date.minute).toUtc().toIso8601String();
String _error(Object error)=>error is QrApiException&&error.code=='PERSONAL_EXAM_CHANGED'?
  _t('Dữ liệu vừa thay đổi. Hãy tải lại.','Data changed. Reload and try again.'):
  _t('Không thể cập nhật lịch thi. Vui lòng thử lại.','Unable to update exams. Try again.');

class PersonalExamPage extends StatefulWidget{
  const PersonalExamPage({super.key,required this.uid,this.header});
  final String uid;
  final Widget? header;
  @override State<PersonalExamPage> createState()=>_PersonalExamPageState();
}
class _PersonalExamPageState extends State<PersonalExamPage>{
  late DateTime _month=DateTime(DateTime.now().year,DateTime.now().month);
  List<Map<String,dynamic>> _items=[];
  String? _cursor,_failure;
  bool _busy=false;
  @override void initState(){super.initState();_load();}
  Future<Map<String,dynamic>> _request(String action,Map<String,dynamic> payload)async{
    requireAttendanceAccount(widget.uid);
    final client=attendanceClient(widget.uid);
    try{
      final result=await client.personalExams(uid:widget.uid,action:action,data:payload);
      requireAttendanceAccount(widget.uid);return result;
    }finally{client.close();}
  }
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_failure=null;if(!more){_items=[];_cursor=null;}});
    try{
      final result=await _request('list',{
        'from':_month.toUtc().toIso8601String(),
        'until':DateTime(_month.year,_month.month+1).toUtc().toIso8601String(),
        if(more)'cursor':_cursor,
      });
      if(mounted)setState((){
        _items=[..._items,...(result['items'] as List).map((r)=>Map<String,dynamic>.from(r as Map))];
        _cursor=result['nextCursor'] as String?;
      });
    }catch(e){if(mounted)setState((){_items=[];_cursor=null;_failure=_error(e);});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _move(int n){
    final next=DateTime(_month.year,_month.month+n);
    if(_busy||next.year<2020||next.year>2099)return;
    setState(()=>_month=next);_load();
  }
  Future<void> _pickMonth()async{
    final picked=await showDatePicker(context:context,initialDate:_month,firstDate:DateTime(2020),lastDate:DateTime(2099,12,31));
    if(!mounted||picked==null)return;
    setState(()=>_month=DateTime(picked.year,picked.month));await _load();
  }
  Future<void> _edit([Map<String,dynamic>? entry])async{
    final result=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>_PersonalExamEditor(
      entry:entry,request:_request)));
    if(mounted&&result==true)await _load();
  }
  Future<void> _delete(Map<String,dynamic> entry)async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Xóa lịch thi cá nhân?','Delete personal exam?')),content:Text(entry['title'] as String),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Hủy','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Xóa','Delete')))]));
    if(!mounted||yes!=true||_busy)return;
    setState(()=>_busy=true);
    try{await _request('delete',{'id':entry['id'],'revision':entry['revision']});}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_error(e))));}
    finally{if(mounted){setState(()=>_busy=false);await _load();}}
  }
  @override Widget build(BuildContext context) {
    final content=SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
      child:RefreshIndicator(onRefresh:_load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),
        padding:const EdgeInsets.fromLTRB(17,16,17,24),children:[
          if(widget.header!=null)widget.header!,
          Text(_t('Lịch do bạn tự nhập, chỉ tài khoản của bạn nhìn thấy; không phải lịch trường công bố.',
            'Your own private entries, not an official school calendar.')),
          if(widget.header!=null)Wrap(spacing:8,runSpacing:8,children:[
            FilledButton.icon(onPressed:_busy?null:()=>_edit(),
              icon:const Icon(Icons.add),label:Text(_t('Thêm lịch thi','Add exam'))),
            TextButton.icon(onPressed:_busy?null:_load,
              icon:const Icon(Icons.refresh),label:Text(_t('Tải lại','Refresh'))),
          ]),
          const SizedBox(height:10),
          V2Panel(child:Row(children:[
            IconButton(onPressed:_busy?null:()=>_move(-1),icon:const Icon(Icons.chevron_left)),
            Expanded(child:TextButton(onPressed:_busy?null:_pickMonth,child:Text(DateFormat('MM/yyyy').format(_month)))),
            IconButton(onPressed:_busy?null:()=>_move(1),icon:const Icon(Icons.chevron_right)),
          ])),
          const SizedBox(height:12),
          if(_busy)const LinearProgressIndicator(),
          if(_failure!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_failure!,error:true,actionLabel:_t('Thử lại','Retry'),onAction:_busy?null:_load),
          if(!_busy&&_failure==null&&_items.isEmpty&&_cursor==null)V2DataState(icon:Icons.event_note_outlined,title:_t('Chưa có lịch thi cá nhân trong tháng này.','No personal exams this month.')),
          for(final entry in _items)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(entry['title'] as String,style:Theme.of(context).textTheme.titleMedium),
              Text('${_format(DateTime.parse(entry['startAt'] as String).toLocal())} – ${_format(DateTime.parse(entry['endAt'] as String).toLocal())}'),
              if((entry['room'] as String).isNotEmpty)Text(entry['room'] as String),
              if((entry['notes'] as String).isNotEmpty)Text(entry['notes'] as String),
              Wrap(children:[TextButton(onPressed:_busy?null:()=>_edit(entry),child:Text(_t('Sửa','Edit'))),
                TextButton(onPressed:_busy?null:()=>_delete(entry),child:Text(_t('Xóa','Delete')))]),
            ]))),
          if(_cursor!=null)TextButton(onPressed:_busy?null:()=>_load(more:true),child:Text(_t('Tải thêm','Load more'))),
        ]),
      ),
    )));
    if(widget.header!=null)return content;
    return Scaffold(
    appBar:AppBar(title:Text(personalExamTitle),actions:[IconButton(onPressed:_busy?null:_load,
      tooltip:_t('Tải lại','Refresh'),icon:const Icon(Icons.refresh))]),
    floatingActionButton:FloatingActionButton.extended(onPressed:_busy?null:()=>_edit(),
      icon:const Icon(Icons.add),label:Text(_t('Thêm lịch thi','Add exam'))),
    body:content,
  );
  }
}

class _PersonalExamEditor extends StatefulWidget{
  const _PersonalExamEditor({required this.entry,required this.request});
  final Map<String,dynamic>? entry;
  final Future<Map<String,dynamic>> Function(String,Map<String,dynamic>) request;
  @override State<_PersonalExamEditor> createState()=>_PersonalExamEditorState();
}
class _PersonalExamEditorState extends State<_PersonalExamEditor>{
  final _form=GlobalKey<FormState>();
  late final _title=TextEditingController(text:widget.entry?['title'] as String? ?? '');
  late final _room=TextEditingController(text:widget.entry?['room'] as String? ?? '');
  late final _notes=TextEditingController(text:widget.entry?['notes'] as String? ?? '');
  late DateTime _start=widget.entry==null?DateTime.now().add(const Duration(days:1)):DateTime.parse(widget.entry!['startAt'] as String).toLocal();
  late DateTime _end=widget.entry==null?_start.add(const Duration(hours:2)):DateTime.parse(widget.entry!['endAt'] as String).toLocal();
  final _requestId=List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  bool _busy=false;String? _failure;
  @override void dispose(){_title.dispose();_room.dispose();_notes.dispose();super.dispose();}
  Future<void> _pick(bool start)async{
    final current=start?_start:_end;
    final date=await showDatePicker(context:context,initialDate:current,firstDate:DateTime(2020),lastDate:DateTime(2099,12,31));
    if(!mounted||date==null)return;
    final selected=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(current));
    if(!mounted||selected==null)return;
    setState((){
      final next=DateTime(date.year,date.month,date.day,selected.hour,selected.minute);
      if(start){_start=next;_end=next.add(const Duration(hours:2));}else{_end=next;}
    });
  }
  Future<void> _save()async{
    if(_busy||!_form.currentState!.validate())return;
    final len=_end.difference(_start);
    if(len<=Duration.zero||len>const Duration(days:1)){
      setState(()=>_failure=_t('Thời lượng phải lớn hơn 0 và tối đa 24 giờ.','Duration must be positive and at most 24 hours.'));return;
    }
    setState((){_busy=true;_failure=null;});
    try{
      final old=widget.entry;
      await widget.request('save',{'title':_title.text.trim(),'room':_room.text.trim(),'notes':_notes.text.replaceAll('\r\n','\n').trim(),
        'startAt':_instant(_start),'endAt':_instant(_end),
        if(old==null)'requestId':_requestId,if(old!=null)'id':old['id'],if(old!=null)'revision':old['revision']});
      if(mounted)Navigator.of(context).pop(true);
    }catch(e){if(mounted)setState(()=>_failure=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(personalExamTitle)),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
      child:Form(key:_form,child:ListView(padding:const EdgeInsets.all(16),children:[
        TextFormField(controller:_title,enabled:!_busy,maxLength:180,decoration:InputDecoration(labelText:_t('Môn / tên kỳ thi','Course / exam title')),
          validator:(v)=>v==null||v.trim().isEmpty?_t('Nhập tên kỳ thi','Enter exam title'):null),
        TextFormField(controller:_room,enabled:!_busy,maxLength:120,decoration:InputDecoration(labelText:_t('Phòng / địa điểm','Room / location'))),
        ListTile(title:Text(_t('Bắt đầu','Start')),subtitle:Text(_format(_start)),onTap:_busy?null:()=>_pick(true)),
        ListTile(title:Text(_t('Kết thúc','End')),subtitle:Text(_format(_end)),onTap:_busy?null:()=>_pick(false)),
        TextFormField(controller:_notes,enabled:!_busy,maxLength:1000,maxLines:4,decoration:InputDecoration(labelText:_t('Ghi chú','Notes'))),
        Text(_t('Múi giờ thiết bị; lịch này chỉ lưu vào tài khoản cá nhân.','Device time zone; this is a private account entry.')),
        if(_busy)const LinearProgressIndicator(),
        if(_failure!=null)Text(_failure!),
        FilledButton(onPressed:_busy?null:_save,child:Text(_t('Lưu','Save'))),
      ])),
    ))),
  );
}
