import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/PlatformOperations.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
String _date(DateTime? date)=>date==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
bool _denied(Object e)=>e is QrApiException&&(e.status==401||e.status==403||e.code=='ACCOUNT_CHANGED');
Future<T> _read<T>(String uid,Future<T> Function(QrApiClient) call)async{
  requireAttendanceAccount(uid);
  final api=attendanceClient(uid);
  try{final data=await call(api);requireAttendanceAccount(uid);return data;}finally{api.close();}
}
Future<({T? value,bool denied})> _part<T>(Future<T> Function() call)async{
  try{return (value:await call(),denied:false);}catch(e){return (value:null,denied:_denied(e));}
}

List<WorkspaceMetric> platformOverviewMetrics(PlatformAnalytics? analytics,PlatformOperations? ops)=>[
  WorkspaceMetric(label:_t('Trường tích hợp','Registered schools'),value:analytics?.counts['registeredSchools']?.toString()??'—',
    icon:Icons.account_balance_outlined),
  WorkspaceMetric(label:_t('Tài khoản','User profiles'),value:analytics?.counts['profileAccounts']?.toString()??'—',
    icon:Icons.groups_outlined,tone:WorkspaceTone.green),
  WorkspaceMetric(label:_t('API phản hồi','API response'),value:ops?.responseMs==null?'—':'${ops!.responseMs} ms',
    icon:Icons.speed_rounded),
  WorkspaceMetric(label:'operationsQueue'.tr,value:ops?.deletionQueue?.label??'—',icon:Icons.pending_actions_outlined,
    tone:WorkspaceTone.amber),
];

class PlatformOverviewPage extends StatefulWidget{
  final String uid;
  final VoidCallback onSchools,onAccounts,onSystem,onAudit;
  final VoidCallback? onUtilities;
  final List<WorkspaceShortcut> utilities;
  const PlatformOverviewPage({super.key,required this.uid,required this.onSchools,required this.onAccounts,
    required this.onSystem,required this.onAudit,this.onUtilities,this.utilities=const []});
  @override State<PlatformOverviewPage> createState()=>_PlatformOverviewPageState();
}
class _PlatformOverviewPageState extends State<PlatformOverviewPage>{
  PlatformAnalytics? _analytics;
  PlatformOperations? _operations;
  bool _busy=false,_failed=false;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState((){_busy=true;_failed=false;_analytics=null;_operations=null;});
    final analytics=_part<PlatformAnalytics>(()=>_read<PlatformAnalytics>(widget.uid,(api)async=>PlatformAnalytics.fromJson(await api.platformAnalytics())));
    final operations=_part<PlatformOperations>(()=>_read<PlatformOperations>(widget.uid,(api)async{
      final timer=Stopwatch()..start();final raw=await api.operationsStatus();timer.stop();
      return PlatformOperations.fromJson(raw,responseMs:timer.elapsedMilliseconds);
    }));
    final a=await analytics,o=await operations;
    if(!mounted)return;
    var blocked=a.denied||o.denied;
    try{requireAttendanceAccount(widget.uid);}catch(_){blocked=true;}
    setState((){
      _analytics=blocked?null:a.value;_operations=blocked?null:o.value;
      _failed=blocked||a.value==null||o.value==null;_busy=false;
    });
  }
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context),data=_analytics,ops=_operations;
    return WorkspaceDetailList(children:[
      V2HomeGreeting(name:_t('Quản trị viên','Administrator'),date:DateTime.now(),role:'Admin'),
      const SizedBox(height:16),
      V2HomeHero(icon:Icons.monitor_heart_outlined,label:_t('Trạng thái hệ thống','System status'),
        title:ops==null?_t('Chưa có kết quả kiểm tra','No check result'):
          ops.attention>0?_t('Có dịch vụ cần chú ý','Workers need attention'):
          ops.unknown>0?_t('API có phản hồi','API responded'):_t('Hoạt động ổn định','Workers healthy'),
        subtitle:ops==null?_t('Theo dõi dịch vụ và trường tích hợp','Monitor services and schools'):
          _t('${ops.healthy} tiến trình tốt · ${ops.unknown} chưa xác định','${ops.healthy} healthy · ${ops.unknown} unknown'),
        button:_t('Giám sát dịch vụ','Monitor services'),buttonIcon:Icons.monitor_heart_outlined,onTap:widget.onSystem,
        status:RestApiConfig.localDemo?_t('Môi trường demo','Demo environment'):''),
      const SizedBox(height:14),
      if(_busy)const LinearProgressIndicator(),
      if(_failed)Text(_t('Một hoặc nhiều nguồn chưa tải được. Hãy làm mới.','One or more sources could not load. Refresh.'),
        style:TextStyle(color:Theme.of(context).colorScheme.error)),
      V2HomeMetrics(metrics:platformOverviewMetrics(data,ops)),
      const SizedBox(height:16),
      WorkspaceShortcutGroup(quickAccess:true,title:_t('Quản trị','Administration'),shortcuts:[
        WorkspaceShortcut(icon:Icons.account_balance_outlined,title:_t('Trường học','Schools'),onTap:widget.onSchools),
        WorkspaceShortcut(icon:Icons.manage_accounts_outlined,title:_t('Tài khoản','Accounts'),onTap:widget.onAccounts),
        WorkspaceShortcut(icon:Icons.monitor_heart_outlined,title:_t('Dịch vụ','Services'),onTap:widget.onSystem),
        WorkspaceShortcut(icon:Icons.history_rounded,title:_t('Nhật ký','Audit'),onTap:widget.onAudit),
      ]),
      const SizedBox(height:18),
      V2HomeSectionTitle(title:_t('Lưu lượng API','API traffic')),
      const SizedBox(height:8),
      V2Panel(child:Column(children:[
        SizedBox(height:92,child:Center(child:Text(_t('Chưa có số liệu lưu lượng theo ngày','Daily traffic telemetry unavailable'),
          textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:12)))),
        Divider(height:1,color:p.border),
        const SizedBox(height:7),
        Row(children:[for(final day in _t('T2|T3|T4|T5|T6|T7|CN','Mon|Tue|Wed|Thu|Fri|Sat|Sun').split('|'))
          Expanded(child:Text(day,textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:10)))]),
        TextButton(onPressed:_busy?null:_load,child:Text('workspaceRefresh'.tr)),
      ])),
      const SizedBox(height:20),
      if(widget.utilities.isNotEmpty)WorkspaceShortcutGroup(title:_t('Tiện ích','Utilities'),shortcuts:widget.utilities,
        trailing:TextButton(onPressed:widget.onUtilities,child:Text(_t('Xem tất cả','View all')))),
    ]);
  }
}

class PlatformSchoolSummary{
  final String id,name,country,status,syncStatus;
  final bool? configured;
  final bool stale,circuitOpen;
  final DateTime? lastSuccess;
  const PlatformSchoolSummary({required this.id,required this.name,required this.country,required this.status,
    required this.configured,required this.syncStatus,required this.stale,required this.circuitOpen,this.lastSuccess});
  factory PlatformSchoolSummary.fromJson(Map<String,dynamic> d){
    final id=d['id'],name=d['name'],country=d['countryCode'],status=d['status'],sync=d['syncStatus'],configured=d['configured'],last=d['lastSuccessAt'];
    if(id is! String||!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(id)||name is! String||name.isEmpty||
      country is! String||!['active','inactive','suspended','unknown'].contains(status)||
      !['running','success','error','unconfigured','unknown'].contains(sync)||
      configured!=null&&configured is! bool||d['stale'] is! bool||d['circuitOpen'] is! bool||
      last!=null&&(last is! String||DateTime.tryParse(last)==null))throw const FormatException('Invalid school summary.');
    return PlatformSchoolSummary(id:id,name:name,country:country,status:status as String,
      configured:configured as bool?,syncStatus:sync as String,stale:d['stale'] as bool,circuitOpen:d['circuitOpen'] as bool,
      lastSuccess:last==null?null:DateTime.parse(last as String));
  }
  bool get needsAttention=>stale||circuitOpen||syncStatus=='error';
  String get syncLabel=>needsAttention?_t('Đồng bộ cần chú ý','Sync needs attention'):
    configured==null?_t('Chưa có trạng thái đồng bộ','No sync status'):
    configured==false?_t('Chưa cấu hình','Not configured'):
    syncStatus=='success'?_t('Đã đồng bộ','Synced'):
    syncStatus=='running'?_t('Đang đồng bộ','Syncing'):_t('Chưa xác định','Unknown');
  String get schoolLabel=>switch(status){
    'active'=>_t('Hoạt động','Active'),'inactive'=>_t('Ngừng hoạt động','Inactive'),
    'suspended'=>_t('Tạm khóa','Suspended'),_=>_t('Chưa xác định','Unknown'),
  };
}

class PlatformSchoolCard extends StatelessWidget{
  final PlatformSchoolSummary school;
  final VoidCallback? onTap;
  const PlatformSchoolCard({super.key,required this.school,this.onTap});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final color=workspaceToneColor(context,school.needsAttention?WorkspaceTone.amber:
      school.configured==true&&school.syncStatus=='success'?WorkspaceTone.green:WorkspaceTone.neutral);
    return V2Panel(onTap:onTap,child:Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
      const V2IconBox(icon:Icons.business_outlined,size:38),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(school.name,style:TextStyle(color:p.ink,fontSize:14,fontWeight:FontWeight.w800)),
        const SizedBox(height:5),
        Text([if(school.configured==true)'API',school.schoolLabel].join(' · '),style:TextStyle(color:p.muted,fontSize:12)),
      ])),
      const SizedBox(width:6),
      Flexible(flex:0,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:92),
        child:V2Badge(label:school.syncLabel,color:color))),
    ]));
  }
}

class PlatformSchoolDirectoryPage extends StatefulWidget{
  final String uid;
  final bool embedded;
  final VoidCallback? onRegistration,onMembershipReview;
  const PlatformSchoolDirectoryPage({super.key,required this.uid,this.embedded=false,this.onRegistration,this.onMembershipReview});
  @override State<PlatformSchoolDirectoryPage> createState()=>_PlatformSchoolDirectoryPageState();
}
class _PlatformSchoolDirectoryPageState extends State<PlatformSchoolDirectoryPage>{
  final List<PlatformSchoolSummary> _rows=[];
  String? _cursor,_error;
  String _search='';
  bool _busy=false,_loaded=false;
  @override void initState(){super.initState();_load();}
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_error=null;if(!more){_rows.clear();_cursor=null;_loaded=false;}});
    try{
      final r=await _read(widget.uid,(api)=>api.platformDirectory(kind:'schools',cursor:more?_cursor:null));
      final raw=r['items'],next=r['nextCursor'];
      if(raw is! List||raw.length>25||next!=null&&(next is! String||next==_cursor))throw const FormatException('Invalid schools page.');
      final rows=raw.map((v)=>PlatformSchoolSummary.fromJson(Map<String,dynamic>.from(v as Map))).toList();
      final ids={for(final row in _rows)row.id};
      if(rows.any((r)=>!ids.add(r.id)))throw const FormatException('Duplicate school.');
      if(mounted)setState((){_rows.addAll(rows);_cursor=next as String?;_loaded=true;});
    }catch(_){if(mounted)setState((){_rows.clear();_cursor=null;_loaded=false;_error=_t('Không tải được danh sách trường. Hãy làm mới.','Could not load schools. Refresh.');});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _detail(PlatformSchoolSummary s)=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(s.name),content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      SelectableText(s.id),Text(s.schoolLabel),const Divider(),Text(s.syncLabel),
      Text('${'schoolApiLastSuccess'.tr}: ${_date(s.lastSuccess)}'),
      if(s.circuitOpen)Text('schoolApiCircuitOpen'.tr),
      if(s.stale)Text('schoolApiStale'.tr),
      const SizedBox(height:10),
      Text(_t('Chỉ xem trạng thái tích hợp; không hiển thị thông tin kết nối hoặc dữ liệu học tập.',
        'Integration status only; connection details and academic records are not displayed.')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(_t('Đóng','Close')))]));
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final rows=_rows.where((s)=>'${s.name} ${s.id}'.toLowerCase().contains(_search));
    final body=WorkspaceDetailList(children:[
      Row(children:[
        Expanded(child:Text(_t('Trường tích hợp','School directory'),style:TextStyle(color:p.ink,fontSize:24,fontWeight:FontWeight.w800))),
        if(widget.onRegistration!=null)OutlinedButton(onPressed:widget.onRegistration,
          style:OutlinedButton.styleFrom(minimumSize:const Size(40,42),padding:EdgeInsets.zero),
          child:const Icon(Icons.add)),
        IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
      ]),
      Text(_loaded?_t('${_rows.length}${_cursor!=null?'+':''} trường đã tải','${_rows.length}${_cursor!=null?'+':''} schools loaded'):
        _t('Quản lý tích hợp đa trường','Multi-school integration'),style:TextStyle(color:p.muted,fontSize:13)),
      const SizedBox(height:16),
      Text(_t('Tìm kiếm','Search'),style:TextStyle(color:p.ink,fontWeight:FontWeight.w700,fontSize:13)),
      const SizedBox(height:8),
      TextField(onChanged:(v)=>setState(()=>_search=v.trim().toLowerCase()),
        decoration:InputDecoration(hintText:_t('Tên trường','School name'),filled:true,fillColor:p.panel)),
      const SizedBox(height:14),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_error!,error:true,actionLabel:'workspaceRefresh'.tr,onAction:_busy?null:()=>_load()),
      if(_loaded)...[
        if(rows.isEmpty)V2DataState(icon:Icons.search_off_outlined,title:_t('Không có trường phù hợp trong dữ liệu đã tải.','No matching schools in loaded data.')),
        for(final s in rows)Padding(padding:const EdgeInsets.only(bottom:10),child:PlatformSchoolCard(school:s,onTap:()=>_detail(s))),
        if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_load(more:true),child:Text('accountLoadMore'.tr)),
      ],
      if(widget.onMembershipReview!=null)OutlinedButton.icon(onPressed:widget.onMembershipReview,
        icon:const Icon(Icons.fact_check_outlined),label:Text(_t('Duyệt thành viên','Membership requests'))),

    ]);
    return widget.embedded?body:Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text(_t('Trường học','Schools'))),body:body);
  }
}

class PlatformAuditPage extends StatefulWidget{
  final String uid;
  final VoidCallback? onOperations;
  const PlatformAuditPage({super.key,required this.uid,this.onOperations});
  @override State<PlatformAuditPage> createState()=>_PlatformAuditPageState();
}
class _PlatformAuditPageState extends State<PlatformAuditPage>{
  final List<Map<String,dynamic>> _rows=[];
  String _kind='account-audit',_search='';
  String? _cursor,_error;
  bool _busy=false,_loaded=false;
  @override void initState(){super.initState();_load();}
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_error=null;if(!more){_rows.clear();_cursor=null;_loaded=false;}});
    try{
      final r=await _read(widget.uid,(api)=>api.platformDirectory(kind:_kind,cursor:more?_cursor:null));
      final raw=r['items'],next=r['nextCursor'];
      if(raw is! List||raw.length>25||next!=null&&(next is! String||next==_cursor))throw const FormatException('Invalid audit page.');
      final rows=raw.map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      final ids={for(final r in _rows)r['id']};
      for(final row in rows){
        if(row['id'] is! String||!ids.add(row['id'])||row['actorUid'] is! String||row['action'] is! String||
          row['kind']!=(_kind=='school-audit'?'school':'account')||row['createdAt'] is! String||
          DateTime.tryParse(row['createdAt'] as String)==null)throw const FormatException('Invalid audit entry.');
      }
      if(mounted)setState((){_rows.addAll(rows);_cursor=next as String?;_loaded=true;});
    }catch(_){if(mounted)setState((){_rows.clear();_cursor=null;_loaded=false;_error=_t('Không tải được nhật ký. Hãy làm mới.','Could not load audit. Refresh.');});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  String _action(Map<String,dynamic> row)=>switch(row['action']){
    'approve-school'=>_t('Duyệt đăng ký trường','Approve school registration'),
    'reject-school'=>_t('Từ chối đăng ký trường','Reject school registration'),
    'suspend'||'restore'||'approve-deletion'||'reject-deletion'=>'accountAction_${row['action']}'.tr,
    _=>_t('Không xác định','Unknown action'),
  };
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final visible=_rows.where((r)=>'${_action(r)} ${r['actorUid']} ${r['targetUid']??r['schoolId']} ${r['action']}'.toLowerCase().contains(_search));
    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text(_t('Nhật ký hệ thống','System audit')),actions:[
      IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
    ]),body:WorkspaceDetailList(children:[
      WorkspaceScopeHeader(icon:Icons.history_rounded,title:_t('Lịch sử quản trị','Administration history'),
        scope:_t('Thao tác tài khoản và quyết định duyệt trường','Account actions and school decisions')),
      const SizedBox(height:12),
      V2Tabs(tabs:[
        for(final kind in [('account-audit',_t('Tài khoản','Accounts')),('school-audit',_t('Duyệt trường','Schools'))])
          V2Tab(label:kind.$2,selected:_kind==kind.$1,onTap:_busy?null:(){if(_kind!=kind.$1){setState(()=>_kind=kind.$1);_load();}}),
      ]),
      const SizedBox(height:8),
      TextField(onChanged:(v)=>setState(()=>_search=v.trim().toLowerCase()),
        decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:_t('Tìm trong nhật ký đã tải','Search loaded audit entries'))),
      const SizedBox(height:12),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_error!,error:true,actionLabel:'workspaceRefresh'.tr,onAction:_busy?null:()=>_load()),
      if(_loaded)...[
        if(visible.isEmpty)V2DataState(icon:Icons.history_rounded,title:_t('Không có bản ghi phù hợp trong dữ liệu đã tải.','No matching entries in loaded data.')),
        for(final row in visible)Padding(padding:const EdgeInsets.only(bottom:10),child:V2Section(
          title:_action(row),children:[
            Text(_date(DateTime.parse(row['createdAt'] as String)),style:TextStyle(color:p.muted,fontSize:12)),
            SelectableText('${_t('Người thực hiện','Actor')}: ${row['actorUid']}'),
            SelectableText('${row['kind']=='school'?_t('Trường','School'):_t('Tài khoản','Account')}: ${row['schoolId']??row['targetUid']}'),
            if((row['reason']??'').toString().isNotEmpty)Text('${_t('Lý do','Reason')}: ${row['reason']}'),
          ])),
        if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_load(more:true),child:Text('accountLoadMore'.tr)),
      ],
      if(widget.onOperations!=null)OutlinedButton.icon(onPressed:widget.onOperations,icon:const Icon(Icons.monitor_heart_outlined),
        label:Text(_t('Trạng thái dịch vụ và đồng bộ','Service and sync status'))),
    ]));
  }
}
