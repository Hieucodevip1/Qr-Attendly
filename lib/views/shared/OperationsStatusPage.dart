import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/models/PlatformOperations.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

String operationsText(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
String _date(DateTime? value)=>value==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(value.toLocal());

WorkspaceTone operationTone(String status)=>switch(status){
  'healthy'=>WorkspaceTone.green,'error'||'stale'=>WorkspaceTone.red,'degraded'=>WorkspaceTone.amber,
  'running'=>WorkspaceTone.blue,_=>WorkspaceTone.neutral,
};
List<WorkspaceMetric> operationMetrics(PlatformOperations? data)=>[
  WorkspaceMetric(label:operationsText('Phản hồi lần kiểm tra','Latest response'),
    value:data?.responseMs==null?'—':'${data!.responseMs} ms',icon:Icons.speed_rounded),
  WorkspaceMetric(label:operationsText('Dịch vụ cần chú ý','Workers needing attention'),
    value:data==null?'—':'${data.attention}',icon:Icons.warning_amber_rounded,tone:WorkspaceTone.amber),
  WorkspaceMetric(label:'operationsQueue'.tr,value:data?.deletionQueue?.label??'—',
    icon:Icons.pending_actions_outlined,tone:WorkspaceTone.blue),
  WorkspaceMetric(label:'operationsConnectorErrors'.tr,value:data?.connectorErrors?.label??'—',
    icon:Icons.cloud_off_outlined,tone:WorkspaceTone.red),
];

class OperationsWorkerCard extends StatelessWidget{
  final PlatformWorker worker;
  const OperationsWorkerCard({super.key,required this.worker});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context),color=workspaceToneColor(context,operationTone(worker.status));
    return V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          V2IconBox(icon:worker.status=='healthy'?Icons.check_circle_outline:Icons.monitor_heart_outlined,color:color),
          const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('operations_${worker.id}'.tr,style:TextStyle(color:p.ink,fontSize:15,fontWeight:FontWeight.w800)),
            V2Badge(label:'operations_${worker.status}'.tr,color:color),
          ])),
        ]),
        const Divider(height:24),
        V2InformationRow(label:'operationsLastAttempt'.tr,value:_date(worker.lastAttempt)),
        V2InformationRow(label:'operationsLastSuccess'.tr,value:_date(worker.lastSuccess)),
        if(worker.failed>0)Text('${'operationsFailed'.tr}: ${worker.failed}',style:TextStyle(color:color)),
        if(worker.truncated)Text('operationsTruncated'.tr,style:TextStyle(color:p.muted)),
        if(worker.configured!=null)Text('${'operationsConfigs'.tr}: ${worker.configured}',style:TextStyle(color:p.muted)),
        if(!worker.scheduled)Text('operationsEventHint'.tr,style:TextStyle(color:p.muted,fontSize:12)),
      ]));
  }
}

class OperationsStatusPage extends StatefulWidget {
  final String uid;
  final bool embedded;
  final List<Widget> actions;
  const OperationsStatusPage({super.key,required this.uid,this.embedded=false,this.actions=const []});
  @override State<OperationsStatusPage> createState()=>_OperationsStatusPageState();
}
class _OperationsStatusPageState extends State<OperationsStatusPage>{
  PlatformOperations? _data;
  bool _busy=false,_error=false;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState((){_busy=true;_error=false;_data=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      client=attendanceClient(widget.uid);
      final timer=Stopwatch()..start();
      final data=await client.operationsStatus();
      timer.stop();
      requireAttendanceAccount(widget.uid);
      final snapshot=PlatformOperations.fromJson(data,responseMs:timer.elapsedMilliseconds);
      if(mounted)setState(()=>_data=snapshot);
    }catch(_){if(mounted)setState(()=>_error=true);}
    finally{client?.close();if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context),data=_data;
    final body=WorkspaceDetailList(children:[
      Row(children:[
        Expanded(child:Text(widget.embedded?operationsText('Hệ thống','System'):'operationsTitle'.tr,style:TextStyle(color:p.ink,fontSize:23,fontWeight:FontWeight.w800))),
        IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
      ]),
      Text('operationsIntro'.tr,style:TextStyle(color:p.muted)),
      const SizedBox(height:16),
      if(widget.embedded)V2HomeMetrics(metrics:[
        WorkspaceMetric(label:'API p95',value:'—',icon:Icons.monitor_heart_outlined),
        WorkspaceMetric(label:operationsText('Thành công','Success'),value:'—',icon:Icons.check_circle_outline,tone:WorkspaceTone.green),
        WorkspaceMetric(label:operationsText('Hàng đợi','Queue'),value:data?.deletionQueue?.label??'—',icon:Icons.cloud_outlined),
        const WorkspaceMetric(label:'Uptime',value:'—',icon:Icons.access_time),
      ])else WorkspaceMetricGrid(metrics:operationMetrics(data)),
      const SizedBox(height:6),
      Text(operationsText('Độ trễ chỉ là lần gọi hiện tại. p95, tỷ lệ thành công và uptime chưa có telemetry.',
        'Latency is for this request only. p95, success rate and uptime have no telemetry.'),style:TextStyle(color:p.muted,fontSize:12)),
      const SizedBox(height:12),
      if(_busy)const LinearProgressIndicator(),
      if(_error)V2DataState(icon:Icons.cloud_off_outlined,title:'operationsLoadError'.tr,error:true,actionLabel:'workspaceRefresh'.tr,onAction:_busy?null:_load),
      if(widget.embedded)...[
        Text(operationsText('Vận hành','Operations'),style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:17)),
        const SizedBox(height:10),
        V2Panel(child:Column(children:[
          ListTile(contentPadding:EdgeInsets.zero,leading:const V2IconBox(icon:Icons.monitor_heart_outlined),
            title:Text(operationsText('Giám sát dịch vụ','Service monitoring')),
            subtitle:Text(operationsText('Trạng thái tiến trình nền','Background worker status')),
            trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>OperationsStatusPage(uid:widget.uid)))),
          const Divider(height:1),
          for(final action in widget.actions)...[action,const Divider(height:1)],
          ListTile(contentPadding:EdgeInsets.zero,leading:const V2IconBox(icon:Icons.sync),
            title:Text(operationsText('Trạng thái lỗi / cache','Errors / cache')),
            subtitle:Text(operationsText('Lỗi kết nối và kiểm tra dự phòng','Connector errors and fallback checks')),
            trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>OperationsStatusPage(uid:widget.uid)))),
        ])),
      ],
      if(data!=null&&!widget.embedded)...[
        WorkspaceScopeHeader(icon:Icons.cloud_done_outlined,title:'operationsReachable'.tr,
          scope:'${'operationsChecked'.tr}: ${_date(data.checkedAt)}'),
        const SizedBox(height:16),
        Text(operationsText('Trạng thái tiến trình nền','Background worker status'),
          style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w800)),
        const SizedBox(height:6),
        Text(operationsText('Không phải kiểm tra riêng từng endpoint xác thực, QR hoặc lịch học.',
          'Not a separate health probe of authentication, QR or timetable endpoints.'),style:TextStyle(color:p.muted,fontSize:12)),
        const SizedBox(height:10),
        for(final worker in data.workers)Padding(padding:const EdgeInsets.only(bottom:10),child:OperationsWorkerCard(worker:worker)),
      ],
      if(widget.actions.isNotEmpty&&!widget.embedded)...[
        const SizedBox(height:8),
        WorkspaceActionSection(title:operationsText('Vận hành','Operations'),children:widget.actions),
      ],
      const SizedBox(height:12),
      Text('operationsBackup'.tr,style:TextStyle(color:p.muted,fontSize:12)),
    ]);
    return widget.embedded?body:Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('operationsTitle'.tr)),body:body);
  }
}
