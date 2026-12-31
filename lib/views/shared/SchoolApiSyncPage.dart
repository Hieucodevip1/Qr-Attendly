import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class SchoolApiSyncPage extends StatefulWidget {
  final String uid,schoolId,schoolName;
  const SchoolApiSyncPage({super.key,required this.uid,required this.schoolId,required this.schoolName});
  @override
  State<SchoolApiSyncPage> createState()=>_SchoolApiSyncPageState();
}
class _SchoolApiSyncPageState extends State<SchoolApiSyncPage>{
  Map<String,dynamic>? _status;
  bool _busy=false;
  String? _error;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load({bool request=false})async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    QrApiClient? client;
    try{
      requireAttendanceAccount(widget.uid);
      client=attendanceClient(widget.uid);
      final result=await client.schoolApiSync(schoolId:widget.schoolId,request:request);
      requireAttendanceAccount(widget.uid);
      if(mounted)setState(()=>_status=result);
    }catch(_){if(mounted)setState((){_status=null;_error='schoolApiLoadError'.tr;});}
    finally{client?.close();if(mounted)setState(()=>_busy=false);}
  }
  String _date(Object? value){
    final parsed=value is String?DateTime.tryParse(value):null;
    return parsed==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(parsed.toLocal());
  }
  Widget _row(String label,Object? value)=>V2InformationRow(label:label.tr,value:'${value??'—'}');
  String _state(Object? s)=>({
    'unconfigured':'schoolApiUnconfigured','running':'schoolApiRunning','success':'schoolApiSuccess','error':'schoolApiError'
  }[s]??'schoolApiUnconfigured').tr;
  String _errorText(Object? code){
    const known={'INVALID_SCHOOL_FEED','SYNC_REVIEW_REQUIRED','SCHOOL_API_UNAVAILABLE','SYNC_SOURCE_LOCKED','SYNC_INTERNAL','SYNC_LEASE_LOST','SYNC_CURSOR_CHANGED'};
    return known.contains(code)?'schoolApiErr_$code'.tr:'schoolApiError'.tr;
  }
  @override
  Widget build(BuildContext context){
    final status=_status,configured=status?['configured']==true;
    final colors=Theme.of(context).colorScheme,p=AuthPalette.of(context);
    final delivery=status?['attendance'];

    return Scaffold(backgroundColor:p.background,appBar:AppBar(title:Text('schoolApiTitle'.tr),actions:[
      IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr)
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:650),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        WorkspaceScopeHeader(icon:Icons.cloud_sync_outlined,title:widget.schoolName,scope:'schoolApiTitle'.tr),
        const SizedBox(height:8),Text('schoolApiIntro'.tr),
        if(_busy)const Padding(padding:EdgeInsets.symmetric(vertical:16),child:LinearProgressIndicator()),
        if(_error!=null)V2DataState(icon:Icons.cloud_off_outlined,title:_error!,error:true,actionLabel:'workspaceRefresh'.tr,onAction:_busy?null:()=>_load()),
        if(status!=null)...[
          const SizedBox(height:16),
          if(configured)...[
            WorkspaceMetricGrid(metrics:[
              for(final item in const [
                ('schoolApiMemberChanges','memberChanges',Icons.groups_outlined,WorkspaceTone.blue),
                ('schoolApiLessonsCreated','lessonsCreated',Icons.event_available_outlined,WorkspaceTone.green),
                ('schoolApiLessonsCancelled','lessonsCancelled',Icons.event_busy_outlined,WorkspaceTone.red),
                ('schoolApiPastSkipped','pastSkipped',Icons.history,WorkspaceTone.neutral),
              ])WorkspaceMetric(label:item.$1.tr,value:status[item.$2] is int?'${status[item.$2]}':'—',
                icon:item.$3,tone:item.$4),
            ]),
            const SizedBox(height:12),
          ],
          V2Panel(child:Padding(padding:const EdgeInsets.all(4),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            V2Heading(title:'schoolApiTitle'.tr,leading:V2IconBox(icon:configured?Icons.cloud_done_outlined:Icons.cloud_off_outlined),
              subtitle:_state(status['status'])),
            if(configured)...[
              const Divider(),
              _row('schoolApiLastSuccess',_date(status['lastSuccessAt'])),
              _row('schoolApiLastAttempt',_date(status['lastAttemptAt'])),
              _row('schoolApiCursor',status['cursor']),
              if(status['hasMore']==true)Text('schoolApiBacklog'.tr),
              if(status['stale']==true)Text('schoolApiStale'.tr,style:TextStyle(color:colors.error)),
              if(status['circuitState']=='open')Text('schoolApiCircuitOpen'.tr,style:TextStyle(color:colors.error)),
              if(status['requestPending']==true)Text('schoolApiQueued'.tr),
              if(status['errorCode']!=null)...[
                const Divider(),Text(_errorText(status['errorCode']),style:TextStyle(color:colors.error)),
                _row('schoolApiRetry',_date(status['retryAt'])),
                Text('schoolApiCacheHint'.tr),
              ],
            ]else Padding(padding:const EdgeInsets.only(top:12),child:Text('schoolApiSetupHint'.tr)),
          ]))),
          if(delivery is Map)...[
            V2Panel(child:Padding(padding:const EdgeInsets.all(4),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              V2Heading(title:'schoolApiAttendanceDelivery'.tr,leading:const V2IconBox(icon:Icons.assignment_turned_in_outlined)),
              if(delivery['enabled']!=true)Text('schoolApiAttendancePaused'.tr),
              _row('schoolApiAttendanceLastSuccess',_date(delivery['lastSuccessAt'])),
              if(delivery['pending']==true)Text('schoolApiAttendancePending'.tr),
              if(delivery['needsReview']==true)Text('schoolApiAttendanceReview'.tr,style:TextStyle(color:colors.error)),
              if(delivery['circuitState']=='open')Text('schoolApiCircuitOpen'.tr),
              if(delivery['retryAt']!=null)_row('schoolApiRetry',_date(delivery['retryAt'])),
            ]))),
          ],
          if(configured)FilledButton.icon(onPressed:_busy||status['requestPending']==true?null:()=>_load(request:true),
            icon:const Icon(Icons.sync_rounded),label:Text('schoolApiRequest'.tr)),
          const SizedBox(height:12),V2Notice(message:'schoolApiCredentialHint'.tr),
        ]
      ])))));
  }
}
