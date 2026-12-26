import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';

/// Account V2 opt-in, installation-local. No FCM requests in demo or web.
/// FCM payloads only signal that the authenticated inbox has changed.
class WorkspacePush {
  static bool get supported=>!kIsWeb&&!RestApiConfig.localDemo&&RestApiConfig.configured&&
    [TargetPlatform.android,TargetPlatform.iOS].contains(defaultTargetPlatform);
  static String _key(String uid)=>'workspace_push_v1_$uid';
  static bool optedIn(String uid)=>supported&&GetStorage().read<bool>(_key(uid))==true;
  static String? _registeredToken,_registeredUid;
  static StreamSubscription<String>? _refresh;
  static Future<void> _queue=Future.value();
  static Future<T> _serial<T>(Future<T> Function() work){
    final next=_queue.then((_)=>work());
    _queue=next.then<void>((_) {},onError:(Object _,StackTrace __){});
    return next;
  }
  static String get _language=>Get.locale?.languageCode=='vi'?'vi':'en';
  static bool _allowed(NotificationSettings s)=>[
    AuthorizationStatus.authorized,AuthorizationStatus.provisional
  ].contains(s.authorizationStatus);

  static Future<void> _register(String uid,String token)async{
    requireAttendanceAccount(uid);
    final client=attendanceClient(uid);
    try{
      await client.pushDevice(token:token,register:true,language:_language);
      requireAttendanceAccount(uid);
      final previous=_registeredUid==uid?_registeredToken:null;
      _registeredUid=uid;
      _registeredToken=token;
      if(previous!=null&&previous!=token){
        try{await client.pushDevice(token:previous,register:false);}catch(_){}
      }
    }finally{client.close();}
  }
  static void _listen(){
    _refresh??=FirebaseMessaging.instance.onTokenRefresh.listen((token){
      final uid=FirebaseAuth.instance.currentUser?.uid;
      if(uid==null||!optedIn(uid))return;
      unawaited(_serial(()async{
        if(FirebaseAuth.instance.currentUser?.uid==uid&&optedIn(uid))await _register(uid,token);
      }).catchError((Object _){}));
    });
  }
  static Future<String?> _token()async{
    final messaging=FirebaseMessaging.instance;
    // APNs token may not yet be available on iOS after installation.
    if(defaultTargetPlatform==TargetPlatform.iOS&&await messaging.getAPNSToken()==null)return null;
    return messaging.getToken().timeout(const Duration(seconds:10));
  }
  static Future<bool> enable(String uid)=>_serial(()async{
    if(!supported)return false;
    requireAttendanceAccount(uid);
    final settings=await FirebaseMessaging.instance.requestPermission(alert:true,badge:true,sound:true);
    if(!_allowed(settings))return false;
    final token=await _token();
    if(token==null)return false;
    await _register(uid,token);
    await GetStorage().write(_key(uid),true);
    _listen();
    return true;
  });
  static Future<void> restore(String uid)=>_serial(()async{
    if(!optedIn(uid))return;
    requireAttendanceAccount(uid);
    if(!_allowed(await FirebaseMessaging.instance.getNotificationSettings()))return;
    final token=await _token();
    if(token!=null)await _register(uid,token);
    _listen();
  });
  static Future<void> disable(String uid)=>_serial(()async{
    if(!supported)return;
    final wasEnabled=optedIn(uid)||_registeredUid==uid;
    await GetStorage().remove(_key(uid));
    if(!wasEnabled||FirebaseAuth.instance.currentUser?.uid!=uid)return;
    // Make a best effort to revoke both the server binding and FCM token;
    // never expose the token or private information in the UI or logs.
    final tokens=<String>{if(_registeredUid==uid&&_registeredToken!=null)_registeredToken!};
    try{
      final token=await _token();
      if(token!=null)tokens.add(token);
    }catch(_){}
    final client=attendanceClient(uid);
    bool removed=true;
    try{
      for(final token in tokens){
        try{await client.pushDevice(token:token,register:false);}
        catch(_){removed=false;}
      }
    }finally{client.close();}
    bool deleted=false;
    try{
      await FirebaseMessaging.instance.deleteToken().timeout(const Duration(seconds:10));
      deleted=true;
    }catch(_){}
    if(_registeredUid==uid){_registeredUid=null;_registeredToken=null;}
    if(!deleted&&(!removed||tokens.isEmpty))throw StateError('Push revocation could not be confirmed.');
  });
}
