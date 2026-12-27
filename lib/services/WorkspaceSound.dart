import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/InboxAlertPlayer.dart';

/// Each account/installation has its own preference; alert sound is independent
/// from school-specific reminder preferences and native push opt-in.
class WorkspaceSound {
  static const modes=['default','silent'];
  static String _key(String uid)=>'workspace_sound_v1_$uid';
  static String mode(String uid){
    try{return GetStorage().read<dynamic>(_key(uid))=='silent'?'silent':'default';}
    catch(_){return 'silent';}
  }
  static Future<void> save(String uid,String mode)async{
    if(!modes.contains(mode))throw ArgumentError('Invalid sound preference');
    await GetStorage().write(_key(uid),mode);
  }
  static final _tracker=InboxSoundTracker();
  static Future<bool> preview()=>playInboxAlert(preview:true);
  static void observe(String uid,String schoolId,String role,SchoolInbox inbox){
    if(!kIsWeb)return;
    try{
      final fresh=_tracker.observe(uid,schoolId,role,inbox.items);
      if(fresh&&mode(uid)=='default')unawaited(playInboxAlert().then<void>((_){}).catchError((Object _){}));
    }catch(_){ /* A sound setting must never cause the inbox to fail. */ }
  }
}

/// No replay on first load, refresh, read, undo, or switching views. One sound
/// per batch, bounded history per authorized scope, independent by account.
class InboxSoundTracker {
  String? _uid;
  final _scopes=<String,_InboxBaseline>{};
  bool observe(String uid,String schoolId,String role,List<SchoolNotification> items){
    if(_uid!=uid){_uid=uid;_scopes.clear();}
    final key='$schoolId:$role';
    final previous=_scopes.remove(key);
    final scope=previous??_InboxBaseline();
    final before=scope.newest;
    final fresh=previous!=null&&items.any((item)=>!item.read&&!scope.ids.contains(item.id)&&
      (before==null||!item.createdAt.isBefore(before)));
    for(final item in items){
      scope.ids.add(item.id);
      if(scope.newest==null||item.createdAt.isAfter(scope.newest!))scope.newest=item.createdAt;
    }
    while(scope.ids.length>256){scope.ids.remove(scope.ids.first);}
    _scopes[key]=scope;
    while(_scopes.length>16){_scopes.remove(_scopes.keys.first);}
    return fresh;
  }
}
class _InboxBaseline {
  final ids=<String>{};
  DateTime? newest;
}
