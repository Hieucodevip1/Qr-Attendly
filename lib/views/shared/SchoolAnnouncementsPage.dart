import 'dart:math';

import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

String get announcementTitle=>profileText('Thông báo trường / lớp','School & class announcements');

class SchoolAnnouncementsPage extends StatefulWidget{
  final String uid,schoolId,role,schoolName;
  const SchoolAnnouncementsPage({super.key,required this.uid,required this.schoolId,required this.role,required this.schoolName});
  @override
  State<SchoolAnnouncementsPage> createState()=>_SchoolAnnouncementsPageState();
}
class _SchoolAnnouncementsPageState extends State<SchoolAnnouncementsPage>{
  QrApiClient? _client;
  List<Map<String,dynamic>> _items=[],_targets=[];
  final _title=TextEditingController(),_message=TextEditingController();
  String? _selected,_error,_draftId;
  String _audience='all';
  bool _busy=false,_truncated=false,_targetsTruncated=false;
  bool get _publisher=>widget.role=='lecturer'||widget.role=='school_admin';
  String _label(String v)=>switch(v){
    'all'=>profileText('Toàn trường','Whole school'),
    'student'=>profileText('Sinh viên','Students'),
    'lecturer'=>profileText('Giảng viên','Lecturers'),
    _=>profileText('Lớp học phần','Class section'),
  };
  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_client?.close();_title.dispose();_message.dispose();super.dispose();}
  Future<Map<String,dynamic>> _call(String action,[Map<String,dynamic> data=const {}])async{
    requireAttendanceAccount(widget.uid);
    final r=await (_client??=attendanceClient(widget.uid)).announcements(schoolId:widget.schoolId,role:widget.role,action:action,data:data);
    requireAttendanceAccount(widget.uid);return r;
  }
  List<Map<String,dynamic>> _rows(Object? v,int max){
    if(v is! List||v.length>max||v.any((x)=>x is! Map<String,dynamic>))throw const FormatException('Invalid announcement response.');
    return v.cast<Map<String,dynamic>>();
  }
  Future<void> _load()async{
    if(_busy||!mounted)return;
    setState((){_busy=true;_error=null;});
    try{
      final r=await _call('list');
      final t=widget.role=='lecturer'?await _call('targets'):null;
      if(!mounted)return;
      final items=_rows(r['items'],50),targets=t==null?<Map<String,dynamic>>[]:_rows(t['targets'],80);
      setState((){
        _items=items;_targets=targets;_truncated=r['truncated']==true;_targetsTruncated=t?['truncated']==true;
        if(!_targets.any((x)=>x['lessonId']==_selected))_selected=null;
      });
    }catch(_){if(mounted)setState(()=>_error=profileText('Không tải được thông báo. Thử lại.','Could not load announcements. Retry.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  String _requestId()=>List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  Future<bool> _confirm(String title,String message)async=>await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(title),content:Text(message),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(profileText('Xác nhận','Confirm')))]))==true;
  String _targetName(Map t)=>"${t['courseTitle']} · ${t['sectionCode']} · ${t['semester']} ${t['academicYear']} (${t['studentCount']} ${profileText('SV','students')})";
  Future<void> _publish()async{
    if(_busy||!_publisher)return;
    final title=_title.text.trim(),message=_message.text.trim(),isLecturer=widget.role=='lecturer';
    if(title.isEmpty||message.isEmpty||title.length>120||message.length>2000||(isLecturer&&_selected==null)){
      setState(()=>_error=profileText('Điền tiêu đề, nội dung và chọn đúng đối tượng.','Enter title, message and audience.'));return;
    }
    final target=isLecturer?_targetName(_targets.firstWhere((t)=>t['lessonId']==_selected)):_label(_audience);
    if(!await _confirm(profileText('Gửi thông báo?','Publish announcement?'),'$target\n\n$title\n$message')||!mounted)return;
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{
      final r=await _call('publish',{'requestId':_draftId??=_requestId(),'title':title,'message':message,
        'audience':isLecturer?'class':_audience,if(isLecturer)'lessonId':_selected});
      if(r['published']!=true)throw const FormatException('Invalid receipt.');
      if(mounted){_title.clear();_message.clear();_draftId=null;}
    }catch(_){if(mounted)setState(()=>_error=profileText('Chưa xác nhận được việc gửi. Giữ nguyên nội dung và thử lại để tránh gửi trùng.','Publication not confirmed. Retry without editing to avoid duplicates.'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted&&_error==null)await _load();
  }
  Future<void> _retract(Map<String,dynamic> item)async{
    if(_busy||!await _confirm(profileText('Thu hồi thông báo?','Retract announcement?'),item['title'].toString())||!mounted)return;
    setState((){_busy=true;_error=null;});
    try{final r=await _call('retract',{'id':item['id']});if(r['retracted']!=true)throw const FormatException();}
    catch(_){if(mounted)setState(()=>_error=profileText('Không thể thu hồi.','Could not retract.'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted&&_error==null)await _load();
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(announcementTitle),actions:[
    IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr)]),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:780),child:
      ListView(padding:const EdgeInsets.all(20),children:[
        V2Heading(title:widget.schoolName,leading:const V2IconBox(icon:Icons.campaign_outlined)),
        if(_publisher)...[
          const SizedBox(height:12),
          V2Section(title:profileText('Soạn thông báo','Compose announcement'),children:[
          if(widget.role=='lecturer')DropdownButtonFormField<String>(key:ValueKey(_selected),initialValue:_selected,isExpanded:true,
            decoration:InputDecoration(labelText:profileText('Chọn lớp học phần được phân công','Choose assigned class')),
            items:_targets.map((t)=>DropdownMenuItem<String>(value:t['lessonId'] as String,child:Text(_targetName(t),overflow:TextOverflow.ellipsis))).toList(),
            onChanged:_busy?null:(v)=>setState((){_selected=v;_draftId=null;}))
          else DropdownButtonFormField<String>(initialValue:_audience,
            decoration:InputDecoration(labelText:profileText('Đối tượng nhận','Audience')),
            items:['all','student','lecturer'].map((v)=>DropdownMenuItem(value:v,child:Text(_label(v)))).toList(),
            onChanged:_busy?null:(v)=>setState((){_audience=v??'all';_draftId=null;})),
          if(_targetsTruncated)Text(profileText('Chỉ hiển thị các lớp gần đây.','Only recent classes are shown.')),
          TextField(controller:_title,enabled:!_busy,maxLength:120,onChanged:(_)=>_draftId=null,
            decoration:InputDecoration(labelText:profileText('Tiêu đề','Title'))),
          TextField(controller:_message,enabled:!_busy,minLines:3,maxLines:5,maxLength:2000,onChanged:(_)=>_draftId=null,
            decoration:InputDecoration(labelText:profileText('Nội dung','Message'))),
          FilledButton.icon(onPressed:_busy?null:_publish,icon:const Icon(Icons.campaign_outlined),label:Text(profileText('Xem trước và gửi','Preview and publish'))),
          ]),
        ],
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)V2Notice(message:_error!,tone:V2NoticeTone.danger),
        const SizedBox(height:16),
        if(_items.isEmpty&&!_busy&&_error==null)V2DataState(icon:Icons.notifications_none_outlined,title:profileText('Chưa có thông báo trong 30 ngày qua.','No announcements in the last 30 days.')),
        for(final item in _items)V2Panel(child:Padding(padding:const EdgeInsets.all(2),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item['title'].toString(),style:Theme.of(context).textTheme.titleMedium),
          Text("${_label(item['audience'].toString())} ${item['sectionCode']??''} · ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(item['createdAt'] as String).toLocal())}",
            style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:8),Text(item['message'].toString()),
          if(item['canRetract']==true)TextButton(onPressed:_busy?null:()=>_retract(item),child:Text(profileText('Thu hồi','Retract'))),
        ]))),
        if(_truncated)Text(profileText('Hiển thị tối đa 50 thông báo gần nhất.','Showing up to 50 recent announcements.')),
      ])))));
}
