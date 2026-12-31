import 'package:flutter/material.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

/// All metrics are school-scoped. Bounded partial scans are indicated, and
/// incomplete attendance reports never become a purported school-wide rate.
class V2SchoolOverview extends StatefulWidget {
  final String uid,schoolId,schoolName;
  final VoidCallback onSync,onAudit,onUtilities,onNotifications;
  final List<WorkspaceShortcut> management,utilities;
  const V2SchoolOverview({super.key,required this.uid,required this.schoolId,required this.schoolName,
    required this.onSync,required this.onAudit,required this.onUtilities,required this.onNotifications,
    required this.management,required this.utilities});
  @override State<V2SchoolOverview> createState()=>_V2SchoolOverviewState();
}

class _V2SchoolOverviewState extends State<V2SchoolOverview>{
  bool _loading=false,_failed=false;
  String _students='—',_lecturers='—',_classes='—',_attendance='—',_term='—',_year='—',_sync='—';
  String? _syncedAt;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_loading)return;
    setState((){_loading=true;_failed=false;_students='—';_lecturers='—';_classes='—';_attendance='—';_term='—';_year='—';_sync='—';_syncedAt=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      final api=attendanceClient(widget.uid);client=api;
      final school=widget.schoolId;
      int students=0,lecturers=0;
      String? cursor;
      final seen=<String>{};
      // Bounded first pages: the plus sign never implies a complete count.
      for(var i=0;i<4;i++){
        final page=await api.schoolMembers(schoolId:school,action:'list',cursor:cursor);
        requireAttendanceAccount(widget.uid);
        if(page['schoolId']!=school||page['items'] is! List)throw const FormatException('Invalid school scope.');
        for(final r in page['items'] as List){
          if(r is! Map||r['uid'] is! String||r['role'] is! String)throw const FormatException();
          if(r['status']=='active'&&r['accountBlocked']!=true&&seen.add('${r['uid']}:${r['role']}')){
            if(r['role']=='student')students++;
            if(r['role']=='lecturer')lecturers++;
          }
        }
        final next=page['nextCursor'];
        if(next!=null&&(next is! String||next==cursor))throw const FormatException();
        cursor=next as String?;
        if(cursor==null)break;
      }
      if(mounted)setState((){_students='$students${cursor==null?'':'+'}';_lecturers='$lecturers${cursor==null?'':'+'}';});
      final sync=await api.schoolApiSync(schoolId:school,request:false);
      requireAttendanceAccount(widget.uid);
      if(mounted)setState((){
        _sync=switch(sync['status']){
          'success'=>homeText('Đã đồng bộ','Synced'),'running'=>homeText('Đang đồng bộ','Syncing'),
          'error'=>homeText('Cần kiểm tra','Needs review'),_=>homeText('Chưa cấu hình','Not configured'),
        };
        _syncedAt=sync['lastSuccessAt'] is String?sync['lastSuccessAt'] as String:null;
      });
      final catalog=AnalyticsTermCatalog();
      for(var i=0;i<3;i++){
        final next=catalog.nextCursor;
        final raw=await api.attendanceAnalytics(schoolId:school,role:'school_admin',action:'terms',
          data:{if(next!=null)'cursor':next,if(catalog.meta!=null)'version':catalog.meta!.version});
        requireAttendanceAccount(widget.uid);
        catalog.append(AnalyticsCatalog.fromJson(raw,school,'school_admin'),requestedCursor:next);
        if(catalog.complete)break;
      }
      final term=catalog.recommended;
      if(term!=null){
        if(mounted)setState((){_term=term.semester;_year=term.academicYear.isEmpty?(term.legacyYear?.toString()??'—'):term.academicYear;});
        final groups=<String>{};String? classCursor;
        for(var i=0;i<4;i++){
          final page=await api.attendanceAnalytics(schoolId:school,role:'school_admin',action:'school-classes',
            data:{'term':term.toJson(),'version':catalog.meta!.version,if(classCursor!=null)'cursor':classCursor});
          requireAttendanceAccount(widget.uid);
          final meta=AnalyticsMeta.fromJson(page,school,'school_admin');
          if(meta.version!=catalog.meta!.version||page['classes'] is! List)throw const FormatException();
          for(final r in page['classes'] as List){
            if(r is! Map||r['groupId'] is! String)throw const FormatException();
            groups.add(r['groupId'] as String);
          }
          final next=page['nextCursor'];
          if(next!=null&&(next is! String||next==classCursor))throw const FormatException();
          classCursor=next as String?;if(classCursor==null)break;
        }
        if(mounted)setState(()=>_classes='${groups.length}${classCursor==null?'':'+'}');
        final report=AnalyticsReport(term);
        for(var i=0;i<6&&!report.complete;i++){
          final next=report.nextCursor;
          final page=await api.attendanceAnalytics(schoolId:school,role:'school_admin',action:'report',
            data:{'term':term.toJson(),if(next!=null)'cursor':next,if(report.meta!=null)'version':report.meta!.version});
          requireAttendanceAccount(widget.uid);
          report.append(AnalyticsPage.fromJson(page,school,'school_admin',term),requestedCursor:next);
        }
        if(mounted&&report.complete&&report.totals.rate!=null)
          setState(()=>_attendance='${report.totals.rate}%');
      }
    }catch(e){
      if(mounted)setState((){
        _failed=true;
        if(e is QrApiException&&(e.status==401||e.status==403||e.code=='ACCOUNT_CHANGED')){
          _students='—';_lecturers='—';_classes='—';_attendance='—';_term='—';_year='—';_sync='—';_syncedAt=null;
        }
      });
    }finally{client?.close();if(mounted)setState(()=>_loading=false);}
  }
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return RefreshIndicator(onRefresh:_load,child:WorkspaceDetailList(children:[
      V2HomeGreeting(name:homeText('Phòng đào tạo','Academic office'),date:DateTime.now(),
        role:homeText('Đại diện trường','School representative')),
      const SizedBox(height:16),
      V2HomeHero(icon:Icons.business_outlined,label:widget.schoolName,
        title:_term=='—'?homeText('Học kỳ chưa xác định','Term unavailable'):_term,
        subtitle:_year,button:homeText('Đồng bộ dữ liệu','Sync data'),buttonIcon:Icons.sync_rounded,onTap:widget.onSync,status:_sync),
      const SizedBox(height:14),
      V2HomeMetrics(metrics:[
        WorkspaceMetric(label:homeText('Sinh viên','Students'),value:_students,icon:Icons.groups_outlined),
        WorkspaceMetric(label:homeText('Lớp học phần','Sections'),value:_classes,icon:Icons.menu_book_outlined),
        WorkspaceMetric(label:homeText('Giảng viên','Lecturers'),value:_lecturers,icon:Icons.person_outline),
        WorkspaceMetric(label:homeText('Tỷ lệ chuyên cần','Attendance rate'),value:_attendance,icon:Icons.check_circle_outline,tone:WorkspaceTone.green),
      ]),
      if(_loading)const Padding(padding:EdgeInsets.only(top:8),child:LinearProgressIndicator()),
      if(_failed)TextButton(onPressed:_loading?null:_load,child:Text(homeText('Một số dữ liệu chưa tải được · Thử lại','Some data unavailable · Retry'))),
      const SizedBox(height:8),
      Text(homeText('Dấu +: số lượng tối thiểu đã tải; —: chưa có số liệu đầy đủ.','+ is a loaded minimum; — is unavailable.'),style:TextStyle(color:p.muted,fontSize:11)),
      const SizedBox(height:22),
      WorkspaceShortcutGroup(quickAccess:true,title:homeText('Quản lý','Management'),shortcuts:widget.management),
      const SizedBox(height:20),
      V2HomeSectionTitle(title:homeText('Hoạt động gần đây','Recent activity'),action:homeText('Xem tất cả','View all'),onTap:widget.onAudit),
      V2Panel(child:Column(children:[
        V2HomeUpdateRow(icon:Icons.history_rounded,title:homeText('Thay đổi lịch','Schedule changes'),
          description:homeText('Xem lịch sử báo nghỉ và học bù','Review cancellations and makeups'),onTap:widget.onAudit),
        Divider(height:1,color:p.border),
        V2HomeUpdateRow(icon:Icons.cloud_outlined,title:homeText('Đồng bộ lịch học','Timetable sync'),
          description:_syncedAt==null?_sync:'$_sync · ${_syncedAt!.replaceAll('T',' ').split('.').first}',onTap:widget.onSync),
      ])),
      const SizedBox(height:20),
      WorkspaceShortcutGroup(title:homeText('Tiện ích','Utilities'),shortcuts:widget.utilities,
        trailing:TextButton(onPressed:widget.onUtilities,child:Text(homeText('Xem tất cả','View all')))),
    ]));
  }
}
