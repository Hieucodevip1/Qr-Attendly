import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';
import 'package:qr_attendly/services/AttendanceAnalyticsExport.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/services/WorkspaceRefresh.dart';

String _error(Object e){
  if(e is QrApiException&&['ANALYTICS_CHANGED','ANALYTICS_LINK_INVALID','PLATFORM_ADMIN_REQUIRED',
    'SCHOOL_ADMIN_REQUIRED','ANALYTICS_UNAVAILABLE','INVALID_ANALYTICS_REQUEST'].contains(e.code))
    return ('analyticsErr_'+e.code).tr;
  return attendanceError(e);
}
String _termLabel(AnalyticsTerm t)=>'${t.semester} · ${t.academicYear.isEmpty?'${'analyticsLegacyYear'.tr} ${t.legacyYear}':t.academicYear}';
String _groupLabel(AnalyticsGroup g)=>[g.courseCode,g.sectionCode].where((s)=>s.isNotEmpty).join(' · ');
String _rate(int? n)=>n==null?'—':'$n%';
String _localized(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;

List<WorkspaceMetric> attendanceMetrics(Map<String,int> counts,{required bool complete})=>[
  for(final entry in const [
    ('present',Icons.check_circle_outline,WorkspaceTone.green),
    ('late',Icons.schedule_outlined,WorkspaceTone.amber),
    ('absent',Icons.event_busy_outlined,WorkspaceTone.red),
    ('excused',Icons.assignment_turned_in_outlined,WorkspaceTone.blue),
  ]) WorkspaceMetric(label:('recStatus_${entry.$1}').tr,
    value:complete?(counts[entry.$1]?.toString()??'—'):'—',icon:entry.$2,tone:entry.$3),
];
Widget _box(AuthPalette p,Widget child)=>V2Panel(child:child);
Widget _countChips(AuthPalette p,Map<String,int> counts)=>Wrap(spacing:7,runSpacing:7,children:[
  for(final k in AttendanceRecord.statuses)Container(
    padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),
    decoration:BoxDecoration(color:p.field,borderRadius:BorderRadius.circular(8)),
    child:Text('${('recStatus_'+k).tr}: ${counts[k]}',style:TextStyle(color:p.ink,fontSize:12)))
]);
Widget _warning(AuthPalette p,String message)=>Container(
  padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:p.accentSoft,borderRadius:BorderRadius.circular(10)),
  child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Icon(Icons.warning_amber_rounded,color:Colors.orange,size:20),const SizedBox(width:8),
    Expanded(child:Text(message,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600,fontSize:13))),
  ]));

/// Uses only the three counted attendance statuses; excused/pending are not
/// silently counted as absent and incomplete reports never render this chart.
class AttendanceBreakdown extends StatelessWidget {
  final Map<String,int> counts;
  const AttendanceBreakdown({super.key,required this.counts});
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    final values=[(key:'present',color:p.success),(key:'late',color:p.warning),(key:'absent',color:p.danger)];
    final total=values.fold(0,(int n,item)=>n+(counts[item.key]??0));
    if(total<=0)return const SizedBox.shrink();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Semantics(label:_localized('Phân bố $total lượt chuyên cần','Breakdown of $total attendance records'),
        child:ClipRRect(borderRadius:BorderRadius.circular(7),child:SizedBox(height:12,child:Row(children:[
          for(final item in values)if((counts[item.key]??0)>0)
            Expanded(flex:counts[item.key]!,child:ColoredBox(color:item.color)),
        ])))),
      const SizedBox(height:10),
      for(final item in values)Padding(padding:const EdgeInsets.only(bottom:6),child:Row(children:[
        Container(width:9,height:9,decoration:BoxDecoration(color:item.color,shape:BoxShape.circle)),
        const SizedBox(width:7),
        Expanded(child:Text(('recStatus_'+item.key).tr,style:TextStyle(color:p.muted,fontSize:12))),
        Text('${counts[item.key]??0} / $total',style:TextStyle(color:p.ink,fontSize:12,fontWeight:FontWeight.w700)),
      ])),
    ]);
  }
}

class AttendanceAnalyticsPage extends StatefulWidget{
  final String uid,schoolId,role,schoolName;
  final bool embedded, classDirectory;
  final Widget? header;
  final WorkspaceRefresh? refresh;
  final VoidCallback? onOpenSchedule;
  const AttendanceAnalyticsPage({super.key,required this.uid,required this.schoolId,
    required this.role,this.schoolName='',this.embedded=false,this.classDirectory=false,
    this.header,this.refresh,this.onOpenSchedule}) : assert(!classDirectory || role == 'lecturer');
  @override
  State<AttendanceAnalyticsPage> createState()=>_AttendanceAnalyticsPageState();
}
class _AttendanceAnalyticsPageState extends State<AttendanceAnalyticsPage>{
  AnalyticsTermCatalog catalog=AnalyticsTermCatalog();
  Map<String,AnalyticsTerm> get terms=>catalog.terms;
  AnalyticsMeta? get catalogMeta=>catalog.meta;
  String? get termCursor=>catalog.nextCursor;
  String? selected,error,notice;
  bool selectedExplicitly=false;
  AnalyticsReport? report;
  QrApiClient? client;
  bool loadingTerms=false,loadingReport=false,exporting=false,savingPolicy=false,pauseRequested=false;
  final search=TextEditingController();
  String filter='';
  bool onlyWarning=false;
  bool get staff=>widget.role!='student';
  bool get admin=>widget.role=='school_admin';
  bool get busy=>loadingTerms||loadingReport||exporting||savingPolicy;
  @override
  void initState(){super.initState();widget.refresh?.add(_loadTerms);_loadTerms();}
  @override
  void dispose(){widget.refresh?.remove(_loadTerms);client?.close();search.dispose();super.dispose();}
  Future<Map<String,dynamic>> _call(String action,Map<String,dynamic> data)async{
    requireAttendanceAccount(widget.uid);
    final api=client??=attendanceClient(widget.uid);
    final result=await api.attendanceAnalytics(schoolId:widget.schoolId,role:widget.role,action:action,data:data);
    requireAttendanceAccount(widget.uid);
    return result;
  }
  Future<void> _loadTerms({bool more=false})async{
    if(busy||more&&termCursor==null)return;
    setState((){loadingTerms=true;error=null;notice=null;});
    bool startReport=false;
    final oldSelected=selectedExplicitly?selected:null;
    final next=more?catalog:AnalyticsTermCatalog();
    try{
      // Student/lecturer catalogs usually complete in a few pages. School-wide
      // catalogs remain paginated to bound school representative reads.
      final limit=admin?1:12;
      for(var i=0;i<limit&&!next.complete;i++){
        final cursor=next.nextCursor;
        final page=AnalyticsCatalog.fromJson(await _call('terms',{
          if(cursor!=null)'cursor':cursor,if(next.meta!=null)'version':next.meta!.version,
        }),widget.schoolId,widget.role);
        if(!mounted)return;
        next.append(page,requestedCursor:cursor);
      }
      if(!mounted)return;
      setState((){
        catalog=next;
        final key=terms.containsKey(oldSelected)?oldSelected:catalog.recommended?.key;
        if(!more||selected!=key){report=null;selected=key;startReport=key!=null;}
        if(!terms.containsKey(oldSelected))selectedExplicitly=false;
      });
    }catch(e){
      if(mounted)setState((){catalog=AnalyticsTermCatalog();report=null;selected=null;
        selectedExplicitly=false;error=_error(e);});
    }finally{if(mounted)setState(()=>loadingTerms=false);}
    if(mounted&&startReport)await _startReport();
  }
  Future<void> _startReport()async{
    final term=terms[selected];
    if(term==null||busy)return;
    setState((){report=AnalyticsReport(term);error=null;notice=null;search.clear();filter='';onlyWarning=false;});
    await _loadReport();
  }
  Future<void> _loadReport()async{
    final current=report;
    if(busy||current==null||current.complete||current.invalidated)return;
    setState((){loadingReport=true;pauseRequested=false;error=null;});
    try{
      // Bounded automatic batches; user can continue large historical reports
      // without implying the partial counts constitute a final result.
      for(var i=0;i<25;i++){
        if(!mounted||current.complete||report!=current||pauseRequested)break;
        final cursor=current.nextCursor;
        final data=await _call('report',{'term':current.term.toJson(),if(cursor!=null)'cursor':cursor,
          if(current.meta!=null||catalogMeta!=null)'version':current.meta?.version??catalogMeta!.version});
        final page=AnalyticsPage.fromJson(data,widget.schoolId,widget.role,current.term);
        if(!mounted||report!=current)break;
        setState((){current.append(page,requestedCursor:cursor);});
      }
    }catch(e){
      if(mounted){
        setState((){
          if(e is FormatException||e is QrApiException&&(e.code=='ANALYTICS_CHANGED'||e.status==403||e.status==401)){
            current.invalidated=true;
            // Revoked access or stale schedule must not leave prior counts visible.
            report=null;catalog=AnalyticsTermCatalog();selected=null;selectedExplicitly=false;
          }
          error=_error(e);
        });
      }
    }finally{if(mounted)setState(()=>loadingReport=false);}
  }
  Future<void> _setPolicy()async{
    if(busy||!admin||catalogMeta==null)return;
    var percent=report?.meta?.warningPercent??catalogMeta!.warningPercent;
    final selectedPercent=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,update)=>AlertDialog(title:Text('analyticsWarningThreshold'.tr),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          Text('analyticsWarningPolicyHint'.tr),
          Slider(min:50,max:100,divisions:50,value:percent.toDouble(),label:'$percent%',
            onChanged:(v)=>update(()=>percent=v.round())),
          Text('$percent%',style:const TextStyle(fontWeight:FontWeight.w800)),
        ]),actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('cancel'.tr)),
          FilledButton(onPressed:()=>Navigator.pop(ctx,percent),child:Text('analyticsApply'.tr)),
        ])));
    if(!mounted||selectedPercent==null||busy)return;
    setState((){savingPolicy=true;error=null;});
    bool saved=false;
    try{
      final result=await _call('policy',{'warningPercent':selectedPercent});
      if(result['warningPercent']!=selectedPercent)throw const FormatException('Invalid policy receipt.');
      saved=true;
    }catch(e){if(mounted)setState(()=>error=_error(e));}
    finally{if(mounted)setState(()=>savingPolicy=false);}
    if(mounted&&saved)await _loadTerms();
  }
  Future<void> _export({String? groupId})async{
    final current=report;
    if(busy||!staff||current==null||!current.complete||current.meta?.source=='unconfigured')return;
    setState((){exporting=true;notice=null;error=null;});
    try{
      requireAttendanceAccount(widget.uid);
      final authorized=AnalyticsMeta.fromJson(await _call('meta',{}),widget.schoolId,widget.role);
      if(authorized.version!=current.meta!.version){
        current.invalidated=true;
        throw const QrApiException('ANALYTICS_CHANGED');
      }
      if(!mounted)return;
      final bytes=buildAttendanceWorkbook(current,schoolId:widget.schoolId,schoolName:widget.schoolName,
        role:widget.role,groupId:groupId,tr:(key)=>key.tr);
      requireAttendanceAccount(widget.uid);
      final name='qr-attendly-${widget.schoolId}-${DateTime.now().millisecondsSinceEpoch}.xlsx';
      final result=await FilePicker.saveFile(fileName:name,bytes:bytes,type:FileType.custom,allowedExtensions:['xlsx']);
      if(mounted)setState(()=>notice=kIsWeb?'analyticsDownloadStarted'.tr:result==null?null:'analyticsExported'.tr);
    }catch(e){if(mounted)setState(()=>error=e is QrApiException?_error(e):'analyticsExportError'.tr);}
    finally{if(mounted)setState(()=>exporting=false);}
  }
  void _openGroup(AnalyticsGroup group){
    final current=report;
    if(current==null||current.meta==null)return;
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_AnalyticsClassPage(
      group:group,meta:current.meta!,complete:current.complete,schoolName:widget.schoolName,
      onExport:current.complete?()=>_export(groupId:group.groupId):null,
      onOpenSchedule:widget.onOpenSchedule)));
  }
  Widget _summary(AuthPalette p,AnalyticsReport r){
    final t=r.totals,m=r.meta;
    final finalRate=r.complete?t.rate:null;
    final complete=r.complete&&t.unavailable==0;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      WorkspaceMetricGrid(key:const Key('v2-analytics-metrics'),metrics:attendanceMetrics(t.counts,complete:complete)),
      const SizedBox(height:12),
      _box(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('analyticsTotal'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:17)),
        const SizedBox(height:8),
        Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
          Text(_rate(finalRate),style:TextStyle(color:p.accent,fontSize:34,fontWeight:FontWeight.w800)),
          const SizedBox(width:12),
          if(finalRate!=null)Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(6),
            child:LinearProgressIndicator(minHeight:10,value:finalRate/100,color:p.accent,backgroundColor:p.accentSoft))),
        ]),
        const SizedBox(height:10),
        Text('${'analyticsLessons'.tr}: ${t.lessons} · ${'analyticsCancelled'.tr}: ${t.cancelled} · ${'analyticsMakeups'.tr}: ${t.makeups}',
          style:TextStyle(color:p.muted,fontSize:12)),
        if(complete)Text('${'recStatus_pending'.tr}: ${t.counts['pending']} · ${'recStatus_unrecorded'.tr}: ${t.counts['unrecorded']}',
          style:TextStyle(color:p.muted,fontSize:12)),
        if(complete&&t.counted>0)...[
          const SizedBox(height:14),
          Text(_localized('Phân bố chuyên cần','Attendance breakdown'),
            style:TextStyle(color:p.ink,fontSize:14,fontWeight:FontWeight.w700)),
          const SizedBox(height:10),
          AttendanceBreakdown(counts:t.counts),
        ],
        if(m!=null)Text('analyticsRateHint'.tr,style:TextStyle(color:p.muted,fontSize:12)),
        if(t.unavailable>0)...[const SizedBox(height:8),_warning(p,'analyticsUnavailableHint'.trArgs(['${t.unavailable}']))],
      ])),
    ]);
  }
  Widget _directoryCard(AuthPalette p,AnalyticsReport report,AnalyticsGroup group){
    final complete=report.complete&&group.totals.unavailable==0;
    final title=group.title.isEmpty?group.courseCode:group.title;
    return V2Panel(
      key:ValueKey('v2-class-${group.groupId}'),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      V2Heading(title:title,leading:const V2IconBox(icon:Icons.school_outlined),subtitle:[
        _groupLabel(group),
        if(complete)'${group.students.length} ${_localized('sinh viên có dữ liệu','students with records')}',
        if(complete)'${'analyticsLessons'.tr}: ${group.totals.lessons}',
        if(!complete)'analyticsDetailIncomplete'.tr,
      ].where((part)=>part.isNotEmpty).join(' · ')),
      const SizedBox(height:10),OutlinedButton.icon(icon:const Icon(Icons.arrow_forward_rounded),
        label:Text('analyticsClassDetail'.tr),onPressed:busy||!report.complete||report.meta==null?null:()=>_openGroup(group)),
      ]),onTap:busy||!report.complete||report.meta==null?null:()=>_openGroup(group));
  }
  Widget _group(AuthPalette p,AnalyticsReport r,AnalyticsGroup g){
    final t=g.totals,m=r.meta!;
    final warned=r.complete&&t.warning(m.warningPercent,m.minCounted);
    return _box(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(g.title.isEmpty?g.courseCode:g.title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:16)),
          if(_groupLabel(g).isNotEmpty)Text(_groupLabel(g),style:TextStyle(color:p.muted,fontSize:12)),
          if(g.occurrenceId.isNotEmpty)Text('${'analyticsUnclassified'.tr} · ${g.occurrenceId}',style:TextStyle(color:p.muted,fontSize:12)),
        ])),
        Text(_rate(r.complete?t.rate:null),style:TextStyle(color:warned?Colors.orange.shade800:p.accent,
          fontSize:22,fontWeight:FontWeight.w800)),
      ]),
      const SizedBox(height:8),
      _countChips(p,t.counts),
      const SizedBox(height:7),
      Text('${'analyticsLessons'.tr}: ${t.lessons} · ${'analyticsCancelled'.tr}: ${t.cancelled} · ${'analyticsMakeups'.tr}: ${t.makeups}',
        style:TextStyle(color:p.muted,fontSize:12)),
      if(t.unavailable>0)...[const SizedBox(height:6),Text('analyticsUnavailableHint'.trArgs(['${t.unavailable}']),
        style:TextStyle(color:p.muted,fontSize:12))],
      if(warned)...[const SizedBox(height:8),_warning(p,'analyticsBelowThreshold'.trArgs(['${m.warningPercent}']))],
      if(widget.role=='lecturer')TextButton.icon(onPressed:busy?null:()=>_openGroup(g),
        icon:const Icon(Icons.groups_outlined),label:Text('analyticsClassDetail'.tr)),
      if(admin&&r.complete)TextButton.icon(onPressed:busy?null:()=>_export(groupId:g.groupId),
        icon:const Icon(Icons.download_outlined),label:Text('analyticsExportClass'.tr)),
    ]));
  }
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),r=report,meta=r?.meta??catalogMeta;
    final groups=r?.groups.values.toList()??<AnalyticsGroup>[];
    groups.sort((a,b)=>a.courseCode.compareTo(b.courseCode)!=0?a.courseCode.compareTo(b.courseCode):a.sectionCode.compareTo(b.sectionCode));
    final warningCount=r?.complete==true&&meta!=null?groups.where((g)=>g.totals.warning(meta.warningPercent,meta.minCounted)).length:0;
    final visibleGroups=groups.where((g)=>(filter.isEmpty||
      '${g.title} ${g.courseCode} ${g.sectionCode} ${g.occurrenceId}'.toLowerCase().contains(filter))&&
      (!onlyWarning||r?.complete==true&&meta!=null&&g.totals.warning(meta.warningPercent,meta.minCounted))).toList(growable:false);
    final title=widget.classDirectory?_localized('Lớp giảng dạy','Teaching classes'):'analyticsTitle'.tr;
    final content=SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:840),
        child:RefreshIndicator(onRefresh:()=>widget.refresh?.run()??_loadTerms(),
          child:CustomScrollView(key:const Key('v2-analytics-scroll'),physics:const AlwaysScrollableScrollPhysics(),slivers:[
          SliverPadding(padding:const EdgeInsets.fromLTRB(20,16,20,6),sliver:SliverList(delegate:SliverChildListDelegate([
            if(widget.header!=null)widget.header!,
            if(widget.schoolName.isNotEmpty&&widget.header==null)Text(widget.schoolName,style:TextStyle(color:p.accent,fontWeight:FontWeight.w700)),
            if(widget.embedded)Align(alignment:Alignment.centerRight,child:TextButton.icon(
              onPressed:busy?null:()=>_loadTerms(),icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr))),
            if(meta?.source=='demo')Text('apiScheduleDemo'.tr,style:TextStyle(color:p.accent,fontSize:12)),
            if(meta?.source=='unconfigured')Text('dashboardRecordsUnavailable'.tr),
            if(terms.isNotEmpty)...[
              const SizedBox(height:8),
              DropdownButtonFormField<String>(value:selected,isExpanded:true,
                decoration:InputDecoration(labelText:'ttSemester'.tr,border:const OutlineInputBorder()),
                items:catalog.ordered.map((term)=>DropdownMenuItem(value:term.key,child:Text(_termLabel(term),overflow:TextOverflow.ellipsis))).toList(),
                onChanged:busy?null:(v){if(v==null)return;setState((){selected=v;selectedExplicitly=true;});_startReport();}),
            ],
            if(selected!=null&&terms[selected]!=null)
              Text(('analyticsTerm_'+catalog.status(terms[selected]!)).tr,style:TextStyle(color:p.muted,fontSize:12)),
            if(termCursor!=null)TextButton(onPressed:busy?null:()=>_loadTerms(more:true),child:Text('analyticsOlderTerms'.tr)),
            if(admin&&catalogMeta!=null)OutlinedButton.icon(onPressed:busy?null:_setPolicy,
              icon:const Icon(Icons.tune),label:Text('${'analyticsWarningThreshold'.tr}: ${meta?.warningPercent??80}%')),
            if(loadingTerms||loadingReport||exporting||savingPolicy)const LinearProgressIndicator(),
            if(loadingReport)TextButton(onPressed:pauseRequested?null:()=>setState(()=>pauseRequested=true),child:Text('analyticsPause'.tr)),
            if(error!=null)...[
              const SizedBox(height:8),Text(error!,style:TextStyle(color:Colors.red.shade700)),
              if(r?.invalidated==true)TextButton(onPressed:busy?null:_startReport,child:Text('workspaceRefresh'.tr)),
            ],
            if(notice!=null)Text(notice!,style:TextStyle(color:p.accent)),
            if(terms.isEmpty&&!loadingTerms&&error==null&&meta?.source!='unconfigured')V2DataState(icon:Icons.calendar_month_outlined,title:'analyticsNoTerms'.tr),
            if(r!=null&&r.started)...[
              const SizedBox(height:12),
              if(!r.complete)_warning(p,'analyticsPartial'.trArgs(['${r.scanned}'])),
              if(!widget.classDirectory&&r.complete&&warningCount>0&&!staff)...[
                _warning(p,'analyticsWarningSummary'.trArgs(['$warningCount','${meta!.warningPercent}'])),
                const SizedBox(height:8),
              ],
              if(!widget.classDirectory)_summary(p,r),
              if(!widget.classDirectory&&staff&&r.complete&&groups.isNotEmpty)
                OutlinedButton.icon(onPressed:busy?null:()=>_export(),icon:const Icon(Icons.download_outlined),label:Text('analyticsExport'.tr)),
              if(r.complete&&groups.isEmpty)V2DataState(icon:Icons.bar_chart_outlined,title:'analyticsEmpty'.tr),
              if(groups.isNotEmpty)...[
                const SizedBox(height:10),TextField(controller:search,decoration:InputDecoration(
                  prefixIcon:const Icon(Icons.search),labelText:'analyticsSearch'.tr,border:const OutlineInputBorder()),
                  onChanged:(v)=>setState(()=>filter=v.trim().toLowerCase())),
                if(!widget.classDirectory&&r.complete&&meta!=null)...[
                  const SizedBox(height:8),
                  V2Tabs(tabs:[
                    V2Tab(key:const Key('v2-analytics-all'),label:_localized('Tất cả','All'),
                      selected:!onlyWarning,onTap:()=>setState(()=>onlyWarning=false)),
                    V2Tab(key:const Key('v2-analytics-warning'),label:_localized('Cần chú ý','Needs attention'),
                      selected:onlyWarning,onTap:()=>setState(()=>onlyWarning=true)),
                  ]),
                ],
                const SizedBox(height:12),
                Text(widget.classDirectory?_localized('Danh sách lớp học','Class directory'):
                  _localized('Theo học phần','By course'),
                  style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w800)),
                if(visibleGroups.isEmpty)Text(_localized('Không có học phần phù hợp','No matching courses'),
                  style:TextStyle(color:p.muted)),
              ],
            ],
          ]))),
          SliverPadding(padding:const EdgeInsets.symmetric(horizontal:20),sliver:SliverList(delegate:SliverChildBuilderDelegate(
            (context,index)=>Padding(padding:const EdgeInsets.only(bottom:10),child:widget.classDirectory?_directoryCard(p,r!,visibleGroups[index]):_group(p,r!,visibleGroups[index])),childCount:visibleGroups.length))),
          SliverPadding(padding:const EdgeInsets.fromLTRB(20,0,20,24),sliver:SliverList(delegate:SliverChildListDelegate([
            if(r!=null&&!r.complete&&!r.invalidated&&!loadingReport)
              FilledButton(onPressed:busy?null:_loadReport,child:Text('analyticsContinue'.tr)),
            if(r?.complete==true&&meta!=null)Text('${'analyticsGeneratedAt'.tr}: ${DateFormat('dd/MM/yyyy HH:mm').format(meta.generatedAt.toLocal())}',
              style:TextStyle(color:p.muted,fontSize:12)),
          ]))),
        ])))));
    if(widget.embedded)return content;
    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text(title),
      actions:[IconButton(tooltip:'workspaceRefresh'.tr,onPressed:busy?null:()=>_loadTerms(),icon:const Icon(Icons.refresh))]),
      body:content);
  }
}

class _AnalyticsClassPage extends StatelessWidget{
  final AnalyticsGroup group;
  final AnalyticsMeta meta;
  final bool complete;
  final String schoolName;
  final Future<void> Function()? onExport;
  final VoidCallback? onOpenSchedule;
  const _AnalyticsClassPage({required this.group,required this.meta,required this.complete,required this.schoolName,this.onExport,this.onOpenSchedule});
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final students=group.students.values.toList()..sort((a,b)=>a.name.compareTo(b.name)!=0?a.name.compareTo(b.name):a.uid.compareTo(b.uid));
    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('analyticsClassDetail'.tr),
      actions:[if(onExport!=null)IconButton(onPressed:()async{
        Navigator.of(context).pop();
        await onExport!();
      },icon:const Icon(Icons.download_outlined),tooltip:'analyticsExportClass'.tr)]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),
        child:ListView.builder(padding:const EdgeInsets.all(20),itemCount:students.length+1,itemBuilder:(context,index){
          if(index==0)return Padding(padding:const EdgeInsets.only(bottom:12),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              WorkspaceScopeHeader(icon:Icons.school_outlined,
                title:group.title.isEmpty?group.courseCode:group.title,
                scope:[schoolName,_groupLabel(group)].where((s)=>s.isNotEmpty).join(' · ')),
              const SizedBox(height:12),
              WorkspaceMetricGrid(metrics:attendanceMetrics(group.totals.counts,
                complete:complete&&group.totals.unavailable==0)),
              if(onOpenSchedule!=null)Padding(padding:const EdgeInsets.only(top:12),child:FilledButton.icon(
                onPressed:(){Navigator.of(context).pop();onOpenSchedule!();},
                icon:const Icon(Icons.calendar_month_outlined),
                label:Text(_localized('Chọn buổi dạy để điểm danh','Choose a lesson for attendance')))),
              const SizedBox(height:16),
              Text(complete&&group.totals.unavailable==0?
                '${students.length} ${_localized('sinh viên có dữ liệu','students with records')}':_localized('Danh sách đã tải','Loaded roster'),
                style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w800)),
              if(!complete||group.totals.unavailable>0)V2Notice(message:'analyticsDetailIncomplete'.tr,tone:V2NoticeTone.warning),
            ]));
          final row=students[index-1],rate=complete&&group.totals.unavailable==0?row.rate:null;
          return Padding(padding:const EdgeInsets.only(bottom:10),child:_box(p,Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const V2IconBox(icon:Icons.person_outline_rounded,size:36),const SizedBox(width:8),
              Expanded(child:Text(row.name.isEmpty?row.uid:row.name,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800))),
              Text(_rate(rate),style:TextStyle(color:p.accent,fontWeight:FontWeight.w800,fontSize:20)),
            ]),
            if(row.name.isNotEmpty)SelectableText(row.uid,style:TextStyle(color:p.muted,fontSize:11)),
            const SizedBox(height:7),_countChips(p,row.counts),
            if(rate!=null&&row.counted>=meta.minCounted&&rate<meta.warningPercent)...[
              const SizedBox(height:8),_warning(p,'analyticsBelowThreshold'.trArgs(['${meta.warningPercent}'])),
            ],
          ])));
        })))));
  }
}

class PlatformAnalyticsPage extends StatefulWidget{
  final String uid;
  const PlatformAnalyticsPage({super.key,required this.uid});
  @override
  State<PlatformAnalyticsPage> createState()=>_PlatformAnalyticsPageState();
}
class _PlatformAnalyticsPageState extends State<PlatformAnalyticsPage>{
  QrApiClient? client;
  late Future<PlatformAnalytics> future=_load();
  Future<PlatformAnalytics> _load()async{
    requireAttendanceAccount(widget.uid);final api=client??=attendanceClient(widget.uid);
    final result=await api.platformAnalytics();requireAttendanceAccount(widget.uid);
    return PlatformAnalytics.fromJson(result);
  }
  @override
  void dispose(){client?.close();super.dispose();}
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('analyticsPlatform'.tr),
      actions:[IconButton(onPressed:()=>setState(()=>future=_load()),tooltip:'workspaceRefresh'.tr,icon:const Icon(Icons.refresh))]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
        child:FutureBuilder<PlatformAnalytics>(future:future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError||!snapshot.hasData)return Center(child:Text(_error(snapshot.error??const FormatException())));
          final result=snapshot.data!;
          return ListView(padding:const EdgeInsets.all(20),children:[
            Text('analyticsPlatformPrivacy'.tr,style:TextStyle(color:p.muted)),
            const SizedBox(height:12),
            WorkspaceMetricGrid(metrics:[
              for(final entry in const [('registeredSchools',Icons.account_balance_outlined),
                ('activeSchools',Icons.verified_outlined)])
                WorkspaceMetric(label:('analyticsMetric_${entry.$1}').tr,value:'${result.counts[entry.$1]}',icon:entry.$2),
            ]),
            const SizedBox(height:20),
            Text('analyticsLast30Days'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
            Text('${DateFormat('dd/MM/yyyy').format(result.from.toLocal())} – ${DateFormat('dd/MM/yyyy').format(result.to.toLocal())}',
              style:TextStyle(color:p.muted,fontSize:12)),
            const SizedBox(height:10),
            WorkspaceMetricGrid(metrics:[
              for(final entry in const [('scheduledOccurrences',Icons.calendar_month_outlined),
                ('qrRounds',Icons.qr_code_scanner_rounded),('lessonChanges',Icons.edit_calendar_outlined)])
                WorkspaceMetric(label:('analyticsMetric_${entry.$1}').tr,value:'${result.counts[entry.$1]}',icon:entry.$2),
            ]),
          ]);
        })))));
  }
}
