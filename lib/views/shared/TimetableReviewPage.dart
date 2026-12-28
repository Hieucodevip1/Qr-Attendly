import 'package:flutter/material.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

class TimetableReviewPage extends StatefulWidget{
 final String uid,schoolId,role;
 const TimetableReviewPage({super.key,required this.uid,required this.schoolId,required this.role});
 @override State<TimetableReviewPage> createState()=>_TimetableReviewPageState();
}
class _TimetableReviewPageState extends State<TimetableReviewPage>{
 late Future<Map<String,dynamic>> _result=_load();
 Future<Map<String,dynamic>> _load()async{
   final client=attendanceClient(widget.uid);
   try{final d=await client.timetableReview(widget.schoolId,widget.role);requireAttendanceAccount(widget.uid);return d;}
   finally{client.close();}
 }
 String _date(dynamic iso){
   final d=DateTime.tryParse(iso?.toString()??'');
   if(d==null)return '';
   final v=d.toUtc().add(const Duration(hours:7));
   String pad(int n)=>n.toString().padLeft(2,'0');
   return '${pad(v.day)}/${pad(v.month)}/${v.year} ${pad(v.hour)}:${pad(v.minute)}';
 }
 String _warning(Map item){
   final raw=item['conflictTitles'];
   final peers=raw is List?raw.whereType<String>().where((title)=>title.trim().isNotEmpty).toList():<String>[];
   final pending=profileText('Trùng lịch — chờ xác nhận','Conflict — pending review');
   if(peers.isEmpty)return pending;
   return '$pending · ${profileText('Trùng với:','Overlaps with:')} ${peers.join(', ')}';
 }
 @override Widget build(BuildContext context)=>Scaffold(
   appBar:AppBar(title:Text(profileText('Lịch cần kiểm tra','Schedule review')),actions:[
     IconButton(onPressed:()=>setState(()=>_result=_load()),icon:const Icon(Icons.refresh))]),
   body:FutureBuilder<Map<String,dynamic>>(future:_result,builder:(context,s){
     if(s.hasError)return Center(child:Text(profileText('Không tải được cảnh báo.','Review unavailable.')));
     if(!s.hasData)return const Center(child:CircularProgressIndicator());
     final data=s.data!,items=data['items'] as List? ??[],missing=data['unassigned'] as List? ??[];
     return ListView(padding:const EdgeInsets.all(16),children:[
       Text(profileText('Buổi học chờ kiểm tra không được kích hoạt điểm danh hoặc nhắc lịch.','Held lessons are not eligible for attendance or reminders.')),
       if(items.isEmpty&&missing.isEmpty)Text(profileText('Không có buổi học cần kiểm tra.','No lessons need review.')),
       for(final item in items.whereType<Map>())ListTile(leading:const Icon(Icons.warning_amber),
         title:Text(item['title'].toString()),subtitle:Text('${_date(item['startAt'])} – ${_date(item['endAt'])} · ${item['room']}\n${_warning(item)}')),
       for(final item in missing.whereType<Map>())ListTile(leading:const Icon(Icons.event_busy),
         title:Text(item['title'].toString()),subtitle:Text('${item['classCode']} · ${profileText('Chưa xếp lịch','Not scheduled')}')),
       if(data['truncated']==true)Text(profileText('Danh sách giới hạn 100 mục.','List limited to 100 items.')),
     ]);
   }));
}
