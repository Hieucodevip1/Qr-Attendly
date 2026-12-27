import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

class OperationsStatusPage extends StatefulWidget {
  final String uid;
  const OperationsStatusPage({super.key, required this.uid});
  @override
  State<OperationsStatusPage> createState()=>_OperationsStatusPageState();
}
class _OperationsStatusPageState extends State<OperationsStatusPage>{
  Map<String,dynamic>? _data;
  bool _busy=false,_error=false;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState((){_busy=true;_error=false;_data=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      client=attendanceClient(widget.uid);
      final data=await client.operationsStatus();
      requireAttendanceAccount(widget.uid);
      if(data['items'] is! List)throw const FormatException('Invalid operations status');
      if(mounted)setState(()=>_data=data);
    }catch(_){if(mounted)setState(()=>_error=true);}
    finally{client?.close();if(mounted)setState(()=>_busy=false);}
  }
  String _date(Object? value){
    final date=value is String?DateTime.tryParse(value):null;
    return date==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
  }
  Widget _worker(Map<dynamic,dynamic> item){
    final state=item['status'],id=item['id'];
    final colors=Theme.of(context).colorScheme;
    final color=state=='healthy'?Colors.green:state=='error'||state=='stale'?colors.error:
      state=='degraded'?Colors.orange.shade800:colors.onSurfaceVariant;
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(state=='healthy'?Icons.check_circle_outline:Icons.info_outline,color:color),
          const SizedBox(width:8),Expanded(child:Text('operations_$id'.tr,style:Theme.of(context).textTheme.titleMedium))]),
        const SizedBox(height:8),
        Text('operations_${state??'unknown'}'.tr,style:TextStyle(color:color,fontWeight:FontWeight.w600)),
        Text('${'operationsLastAttempt'.tr}: ${_date(item['lastAttemptAt'])}'),
        Text('${'operationsLastSuccess'.tr}: ${_date(item['lastSuccessAt'])}'),
        if(item['failed'] is int && (item['failed'] as int)>0)Text('${'operationsFailed'.tr}: ${item['failed']}'),
        if(item['truncated']==true)Text('operationsTruncated'.tr),
        if(item['configured'] is int)Text('${'operationsConfigs'.tr}: ${item['configured']}'),
        if(item['scheduled']==false)Text('operationsEventHint'.tr,style:Theme.of(context).textTheme.bodySmall),
      ])));
  }
  @override
  Widget build(BuildContext context){
    final data=_data,items=data?['items'],queue=data?['deletionQueue'],connectorErrors=data?['connectorErrors'];
    return Scaffold(appBar:AppBar(title:Text('operationsTitle'.tr),actions:[
      IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:650),
      child:ListView(padding:const EdgeInsets.all(16),children:[
        Text('operationsIntro'.tr),
        if(_busy)const LinearProgressIndicator(),
        if(_error)Text('operationsLoadError'.tr,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(data!=null)...[
          const SizedBox(height:12),
          Text('operationsReachable'.tr),
          Text('${'operationsChecked'.tr}: ${_date(data['checkedAt'])}'),
          if(queue is Map)Text('${'operationsQueue'.tr}: ${queue['count']}${queue['truncated']==true?'+':''}'),
          if(connectorErrors is Map)Text('${'operationsConnectorErrors'.tr}: ${connectorErrors['count']}${connectorErrors['truncated']==true?'+':''}'),
          if(items is List)for(final item in items)if(item is Map)_worker(item),
        ],
        const SizedBox(height:12),Text('operationsBackup'.tr),
      ])))));
  }
}
