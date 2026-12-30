import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart' show profileText;
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String _state(Object? s)=>({
  'active':'accountActive','suspended':'accountSuspended','revoked':'accountRevoked',
  'deletion_pending':'accountDeletionPending','closing':'accountClosing','deleted':'accountDeleted',
}[s]??'accountUnknown').tr;
String _error(Object e){
  final code=e is QrApiException?e.code:'';
  const known={'RECENT_LOGIN_REQUIRED','DELETION_REVIEW_REQUIRED','SOURCE_STATUS_LOCKED','ACCOUNT_ACTION_LOCKED','PROTECTED_ACCOUNT','ACCOUNT_RESTRICTED'};
  return known.contains(code)?'accountErr_$code'.tr:'workspaceActionFailed'.tr;
}
String _date(Object? s){
  final d=s is String?DateTime.tryParse(s):null;
  return d==null?'—':DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());
}
Future<Map<String,dynamic>> _call(String uid,Future<Map<String,dynamic>> Function(QrApiClient) op)async{
  requireAttendanceAccount(uid);
  final client=attendanceClient(uid);
  try{final result=await op(client);requireAttendanceAccount(uid);return result;}finally{client.close();}
}
Future<String?> _reason(BuildContext context,String action,{String? hint})async{
  final controller=TextEditingController();
  try{return await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(action),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(hint!=null)Text(hint),
      TextField(controller:controller,maxLength:240,minLines:2,maxLines:4,decoration:InputDecoration(labelText:'accountReason'.tr)),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('cancel'.tr)),
      FilledButton(onPressed:()=>controller.text.trim().length>=3?Navigator.pop(ctx,controller.text.trim()):null,
        child:Text('accountConfirm'.tr))],
  ));}finally{controller.dispose();}
}
class AccountLifecyclePage extends StatefulWidget{
  final String uid;
  const AccountLifecyclePage({super.key,required this.uid});
  @override
  State<AccountLifecyclePage> createState()=>_AccountLifecyclePageState();
}
class _AccountLifecyclePageState extends State<AccountLifecyclePage>{
  Map<String,dynamic>? _status;
  bool _busy=false;
  String? _errorText;
  @override
  void initState(){super.initState();_run('status');}
  Future<void> _run(String action)async{
    if(_busy)return;
    setState((){_busy=true;_errorText=null;});
    try{
      final r=await _call(widget.uid,(c)=>c.accountLifecycle(action));
      if(r['uid']!=widget.uid)throw const FormatException('Account scope.');
      if(mounted)setState(()=>_status=r);
    }catch(e){if(mounted)setState(()=>_errorText=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _request()async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('accountDeleteRequest'.tr),
      content:Text('accountDeleteWarning'.tr),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('accountConfirm'.tr))]));
    if(mounted&&yes==true)await _run('request-deletion');
  }
  @override
  Widget build(BuildContext context){
    final status=_status?['status'];
    return Scaffold(appBar:AppBar(title:Text('accountLifecycleTitle'.tr),actions:[
      IconButton(onPressed:_busy?null:()=>_run('status'),icon:const Icon(Icons.refresh),tooltip:'workspaceRefresh'.tr)
    ]),body:WorkspaceDetailList(children:[
      if(_busy)const LinearProgressIndicator(),
      if(_errorText!=null)Text(_errorText!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(_status!=null)...[
        Text(_state(status),style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:12),Text('accountDeleteWarning'.tr),
        if(_status!['requestedAt']!=null)Text('${'accountRequestedAt'.tr}: ${_date(_status!['requestedAt'])}'),
        if(_status!['reviewReason']!=null)Text('${'accountReason'.tr}: ${_status!['reviewReason']}'),
        const SizedBox(height:16),
        if(status=='active'||status=='suspended')OutlinedButton.icon(onPressed:_busy?null:_request,
          icon:const Icon(Icons.delete_outline),label:Text('accountDeleteRequest'.tr)),
        if(status=='deletion_pending')FilledButton(onPressed:_busy?null:()=>_run('cancel-deletion'),child:Text('accountCancelDeletion'.tr)),
        if(status=='closing')Text('accountClosureInProgress'.tr),
      ],
    ]));
  }
}
class SchoolMembersPage extends StatefulWidget{
  final String uid,schoolId,schoolName;
  const SchoolMembersPage({super.key,required this.uid,required this.schoolId,required this.schoolName});
  @override
  State<SchoolMembersPage> createState()=>_SchoolMembersPageState();
}
class _SchoolMembersPageState extends State<SchoolMembersPage>{
  List<Map<String,dynamic>> _rows=[];
  String? _cursor,_errorText;
  bool _busy=false,_audit=false;
  String _filter='',_roleFilter='all';
  @override
  void initState(){super.initState();_load();}
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_errorText=null;if(!more){_rows=[];_cursor=null;}});
    try{
      final r=await _call(widget.uid,(c)=>c.schoolMembers(schoolId:widget.schoolId,action:_audit?'audit':'list',cursor:more?_cursor:null));
      if(r['schoolId']!=widget.schoolId||r['items'] is! List)throw const FormatException('Invalid scope.');
      final rows=(r['items'] as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if(mounted)setState((){_rows.addAll(rows);_cursor=r['nextCursor'] as String?;});
    }catch(e){if(mounted)setState((){_rows=[];_cursor=null;_errorText=_error(e);});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _change(Map<String,dynamic> row,String action)async{
    final reason=await _reason(context,('memberAction_'+action).tr,hint:'memberChangeHint'.tr);
    if(!mounted||reason==null)return;
    setState(()=>_busy=true);
    try{
      await _call(widget.uid,(c)=>c.schoolMembers(schoolId:widget.schoolId,action:action,uid:row['uid'] as String,role:row['role'] as String,reason:reason));
      if(mounted){setState(()=>_busy=false);await _load();}
    }catch(e){if(mounted)setState(()=>_errorText=_error(e));}
    finally{if(mounted&&_busy)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('schoolMembersTitle'.tr),actions:[
    IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.refresh)),
  ]),body:WorkspaceDetailList(children:[
    WorkspaceScopeHeader(icon: Icons.school_outlined, title: widget.schoolName,
      scope: profileText('Quản lý thành viên trong trường', 'School membership management')),
    const SizedBox(height:8),
    SegmentedButton<bool>(segments:[ButtonSegment(value:false,label:Text('schoolMembersTitle'.tr)),ButtonSegment(value:true,label:Text('memberAudit'.tr))],
      selected:{_audit},onSelectionChanged:_busy?null:(v){setState(()=>_audit=v.first);_load();}),
    if(!_audit)...[
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:4,children:[
        for(final role in ['all','student','lecturer'])ChoiceChip(
          label:Text(role=='all'?profileText('Tất cả','All'):role=='student'?profileText('Sinh viên','Students'):profileText('Giảng viên','Lecturers')),
          selected:_roleFilter==role,onSelected:(_)=>setState(()=>_roleFilter=role)),
      ]),
      const SizedBox(height:8),TextField(onChanged:(v)=>setState(()=>_filter=v.trim().toLowerCase()),
        decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:'memberFilterLoaded'.tr)),
    ],
    if(_busy)const LinearProgressIndicator(),
    if(_errorText!=null)Text(_errorText!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    for(final r in _rows.where((v)=>_audit||(_roleFilter=='all'||v['role']==_roleFilter)&&(_filter.isEmpty||'${v['name']} ${v['uid']} ${v['role']}'.toLowerCase().contains(_filter))))
      Card(child:_audit?ListTile(title:Text('${_state(r['previous'])} → ${_state(r['status'])}'),
        subtitle:Text('${r['targetUid']} · ${r['role']}\n${r['reason']}\n${_date(r['createdAt'])} · ${r['actorUid']}')):
        ListTile(title:Text((r['name'] as String? ?? '').isEmpty?'${r['uid']}':r['name'] as String),
          subtitle:Text('${r['uid']} · ${(r['role'] as String).tr}\n${_state(r['status'])} · ${r['source']=='school_api'?'schoolApiTitle'.tr:'memberManual'.tr}'
            '${r['accountBlocked']==true?' · ${'accountRestricted'.tr}':''}'),
          trailing:r['uid']==widget.uid?null:PopupMenuButton<String>(enabled:!_busy,onSelected:(action)=>_change(r,action),itemBuilder:(_)=>[
            if(r['status']=='active')PopupMenuItem(value:'suspend',child:Text('memberAction_suspend'.tr)),
            if(r['status']!='revoked')PopupMenuItem(value:'revoke',child:Text('memberAction_revoke'.tr)),
            if(r['status']!='active')PopupMenuItem(value:'restore',child:Text('memberAction_restore'.tr)),
          ]))),
    if(!_audit&&_rows.isNotEmpty&&!_rows.any((v)=>(_roleFilter=='all'||v['role']==_roleFilter)&&
      (_filter.isEmpty||'${v['name']} ${v['uid']} ${v['role']}'.toLowerCase().contains(_filter))))
      Text(profileText('Không có thành viên phù hợp trong dữ liệu đã tải.','No matching members in loaded data.')),
    if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_load(more:true),child:Text('accountLoadMore'.tr)),
    if(!_busy&&_rows.isEmpty&&_errorText==null)Text('accountNoRows'.tr),
  ]));
}
class PlatformAccountsPage extends StatefulWidget{
  final String uid;
  const PlatformAccountsPage({super.key,required this.uid});
  @override
  State<PlatformAccountsPage> createState()=>_PlatformAccountsPageState();
}
class _PlatformAccountsPageState extends State<PlatformAccountsPage>{
  final _search=TextEditingController();
  List<Map<String,dynamic>> _rows=[];
  String? _cursor,_errorText;
  bool _busy=false,_deletions=false;
  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_search.dispose();super.dispose();}
  Future<void> _load({bool more=false})async{
    if(_busy||more&&_cursor==null)return;
    setState((){_busy=true;_errorText=null;if(!more){_rows=[];_cursor=null;}});
    try{
      final search=_search.text.trim();
      final r=await _call(widget.uid,(c)=>c.platformAccounts(action:_deletions?'deletion-list':'list',
        cursor:more?_cursor:null,uid:!_deletions&&search.isNotEmpty?search:null));
      final rows=(r['items'] as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if(mounted)setState((){_rows.addAll(rows);_cursor=r['nextCursor'] as String?;});
    }catch(e){if(mounted)setState(()=>_errorText=_error(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _change(Map<String,dynamic> row,String action)async{
    final reason=await _reason(context,('accountAction_'+action).tr,
      hint:action=='approve-deletion'?'accountApprovalHint'.tr:'accountControlHint'.tr);
    if(!mounted||reason==null)return;
    setState(()=>_busy=true);
    try{
      await _call(widget.uid,(c)=>c.platformAccounts(action:action,uid:row['uid'] as String,reason:reason));
      if(mounted){setState(()=>_busy=false);await _load();}
    }catch(e){if(mounted)setState(()=>_errorText=_error(e));}
    finally{if(mounted&&_busy)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('platformAccountsTitle'.tr),actions:[
    IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.refresh))
  ]),body:WorkspaceDetailList(children:[
    WorkspaceScopeHeader(icon: Icons.admin_panel_settings_outlined, title: 'platformAccountsTitle'.tr,
      scope: profileText('Quản lý tài khoản toàn hệ thống', 'Platform account management')),
    const SizedBox(height: 14),
    SegmentedButton<bool>(segments:[ButtonSegment(value:false,label:Text('accountDirectory'.tr)),ButtonSegment(value:true,label:Text('accountDeletionRequests'.tr))],
      selected:{_deletions},onSelectionChanged:_busy?null:(v){setState(()=>_deletions=v.first);_load();}),
    if(!_deletions)...[
      const SizedBox(height:12),TextField(controller:_search,enabled:!_busy,onSubmitted:(_)=>_load(),
        decoration:InputDecoration(labelText:'accountSearchUid'.tr,suffixIcon:IconButton(onPressed:_busy?null:()=>_load(),icon:const Icon(Icons.search)))),
    ],
    if(_busy)const LinearProgressIndicator(),
    if(_errorText!=null)Text(_errorText!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    for(final r in _rows)
      Card(child:ListTile(title:Text((r['name'] as String? ?? '').isNotEmpty?r['name'] as String:'${r['uid']}'),
        subtitle:Text('${r['uid']}\n${_state(r['status'])}${r['requestedAt']!=null?' · ${_date(r['requestedAt'])}':''}'),
        trailing:r['uid']==widget.uid?null:PopupMenuButton<String>(enabled:!_busy,onSelected:(v)=>_change(r,v),itemBuilder:(_)=>[
          if(r['status']=='active')PopupMenuItem(value:'suspend',child:Text('accountAction_suspend'.tr)),
          if(r['status']=='suspended')PopupMenuItem(value:'restore',child:Text('accountAction_restore'.tr)),
          if(r['status']=='deletion_pending')...[
            PopupMenuItem(value:'approve-deletion',child:Text('accountAction_approve-deletion'.tr)),
            PopupMenuItem(value:'reject-deletion',child:Text('accountAction_reject-deletion'.tr)),
          ],
        ]))),
    if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_load(more:true),child:Text('accountLoadMore'.tr)),
    if(!_busy&&_rows.isEmpty&&_errorText==null)Text('accountNoRows'.tr),
  ]));
}
