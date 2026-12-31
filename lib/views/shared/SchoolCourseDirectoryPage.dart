import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;

/// This catalog reads schedule metadata only, not individual attendance evidence.
class SchoolCourseDirectoryPage extends StatefulWidget{
  final String uid,schoolId,schoolName;
  final VoidCallback? onSchedule;
  const SchoolCourseDirectoryPage({super.key,required this.uid,required this.schoolId,required this.schoolName,this.onSchedule});
  @override State<SchoolCourseDirectoryPage> createState()=>_SchoolCourseDirectoryPageState();
}
class _SchoolCourseDirectoryPageState extends State<SchoolCourseDirectoryPage>{
  AnalyticsTermCatalog _terms=AnalyticsTermCatalog();
  String? _selected,_cursor,_error;
  bool _busy=false,_loaded=false;
  String _search='';
  int _scanned=0;
  final Map<String,Map<String,dynamic>> _classes={};
  @override void initState(){super.initState();_loadTerms();}
  Future<Map<String,dynamic>> _call(String action,Map<String,dynamic> data)async{
    requireAttendanceAccount(widget.uid);
    final c=attendanceClient(widget.uid);
    try{
      final result=await c.attendanceAnalytics(schoolId:widget.schoolId,role:'school_admin',action:action,data:data);
      requireAttendanceAccount(widget.uid);
      return result;
    }finally{c.close();}
  }
  void _resetClasses(){_classes.clear();_cursor=null;_loaded=false;_scanned=0;}
  void _failed(){
    _terms=AnalyticsTermCatalog();_selected=null;_resetClasses();
    _error=_t('Không tải được dữ liệu học phần. Hãy thử làm mới.','Could not load courses. Please refresh.');
  }
  Future<void> _loadTerms({bool more=false})async{
    if(_busy||more&&_terms.nextCursor==null)return;
    setState((){_busy=true;_error=null;if(!more){_terms=AnalyticsTermCatalog();_selected=null;_resetClasses();}});
    bool start=false;
    try{
      final raw=await _call('terms',{if(more)'cursor':_terms.nextCursor,if(_terms.meta!=null)'version':_terms.meta!.version});
      final page=AnalyticsCatalog.fromJson(raw,widget.schoolId,'school_admin');
      if(!mounted)return;
      setState((){
        _terms.append(page,requestedCursor:more?_terms.nextCursor:null);
        if(_selected==null){_selected=_terms.recommended?.key;start=_selected!=null;}
      });
    }catch(_){if(mounted)setState(_failed);}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted&&start)await _loadClasses();
  }
  Future<void> _loadClasses({bool more=false})async{
    final term=_terms.terms[_selected],version=_terms.meta?.version;
    if(_busy||term==null||version==null||more&&_cursor==null)return;
    setState((){_busy=true;_error=null;if(!more)_resetClasses();});
    try{
      final raw=await _call('school-classes',{'term':term.toJson(),'version':version,if(more)'cursor':_cursor});
      final meta=AnalyticsMeta.fromJson(raw,widget.schoolId,'school_admin');
      final responseTerm=AnalyticsTerm.fromJson(Map<String,dynamic>.from(raw['term'] as Map));
      final entries=raw['classes'],scanned=raw['scanned'],cursor=raw['nextCursor'];
      if(meta.version!=version||responseTerm.key!=term.key||entries is! List||entries.length>100||
        scanned is! int||scanned<0||scanned>100||(cursor!=null&&cursor is! String)||
        (more&&cursor==_cursor))throw const FormatException('Invalid course page.');
      final page=<String,Map<String,dynamic>>{};
      for(final entry in entries){
        final row=Map<String,dynamic>.from(entry as Map);
        final id=row['groupId'],lessons=row['lessons'],cancelled=row['cancelled'];
        if(id is! String||id.isEmpty||page.containsKey(id)||lessons is! int||lessons<0||
          cancelled is! int||cancelled<0||lessons+cancelled>scanned||
          ['title','courseCode','sectionCode','occurrenceId'].any((k)=>row[k] is! String))throw const FormatException('Invalid course.');
        page[id]=row;
      }
      if(!mounted)return;
      setState((){
        for(final entry in page.entries){
          final old=_classes[entry.key],row=entry.value;
          if(old==null){_classes[entry.key]=row;}
          else{
            old['lessons']=(old['lessons'] as int)+(row['lessons'] as int);
            old['cancelled']=(old['cancelled'] as int)+(row['cancelled'] as int);
          }
        }
        _cursor=cursor as String?;_scanned+=scanned;_loaded=true;
      });
    }catch(_){if(mounted)setState(_failed);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final rows=_classes.values.where((v)=>'${v['title']} ${v['courseCode']} ${v['sectionCode']}'.toLowerCase().contains(_search)).toList()
      ..sort((a,b)=>(a['title'] as String).compareTo(b['title'] as String));
    return Scaffold(backgroundColor:p.background,
      appBar:AppBar(title:Text(_t('Học phần','Courses')),actions:[
        IconButton(onPressed:_busy?null:()=>_loadTerms(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
      ]),body:WorkspaceDetailList(children:[
        WorkspaceScopeHeader(icon:Icons.menu_book_outlined,title:widget.schoolName,scope:_t('Học phần theo học kỳ','Courses by term')),
        const SizedBox(height:12),
        if(_terms.terms.isNotEmpty)DropdownButtonFormField<String>(
          initialValue:_selected,isExpanded:true,
          decoration:InputDecoration(labelText:_t('Học kỳ','Term')),
          items:_terms.ordered.map((t)=>DropdownMenuItem(value:t.key,child:Text(
            '${t.semester} · ${t.academicYear.isEmpty?t.legacyYear:t.academicYear}',overflow:TextOverflow.ellipsis))).toList(),
          onChanged:_busy?null:(v){if(v!=null){setState(()=>_selected=v);_loadClasses();}}),
        if(_terms.nextCursor!=null)TextButton(onPressed:_busy?null:()=>_loadTerms(more:true),child:Text('analyticsOlderTerms'.tr)),
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_error!,error:true,actionLabel:'workspaceRefresh'.tr,onAction:_busy?null:()=>_loadTerms()),
        if(!_busy&&_terms.terms.isEmpty&&_error==null)V2DataState(icon:Icons.calendar_month_outlined,title:'analyticsNoTerms'.tr),
        if(_loaded)...[
          TextField(onChanged:(v)=>setState(()=>_search=v.trim().toLowerCase()),
            decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:_t('Tìm tên hoặc mã học phần','Search course name or code'))),
          const SizedBox(height:12),
          Text(_cursor==null?_t('${_classes.length} nhóm học phần trong học kỳ','${_classes.length} course groups in term'):
            _t('${_classes.length} nhóm từ $_scanned buổi đã tải (chưa đủ học kỳ)','${_classes.length} groups from $_scanned loaded lessons (partial term)'),
            style:TextStyle(color:p.muted,fontSize:12)),
          const SizedBox(height:8),
          if(rows.isEmpty)V2DataState(icon:Icons.search_off_outlined,title:_t('Không có học phần phù hợp','No matching courses')),
          for(final row in rows)Padding(padding:const EdgeInsets.only(bottom:8),
            child:V2Panel(child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                const V2IconBox(icon:Icons.menu_book_outlined),const SizedBox(width:12),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text((row['title'] as String).isEmpty?_t('Chưa có tên','Unnamed'):row['title'] as String,
                    style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
                  Text([row['courseCode'],row['sectionCode'],row['occurrenceId']].where((v)=>(v as String).isNotEmpty).join(' · '),
                    style:TextStyle(color:p.muted,fontSize:12)),
                  const SizedBox(height:8),Wrap(spacing:6,runSpacing:6,children:[
                    V2Badge(label:'${row['lessons']} ${_t('buổi học','lessons')}'),
                    if(row['cancelled']!=0)V2Badge(label:'${row['cancelled']} ${_t('buổi nghỉ','cancelled')}'),
                  ]),
                ])),
              ]))),
          if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_loadClasses(more:true),child:Text('accountLoadMore'.tr)),
        ],
        if(widget.onSchedule!=null)OutlinedButton.icon(onPressed:widget.onSchedule,icon:const Icon(Icons.calendar_month_outlined),
          label:Text(_t('Xem lịch toàn trường','View school timetable'))),
      ]));
  }
}
