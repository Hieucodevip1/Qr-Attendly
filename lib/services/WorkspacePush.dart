import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qr_attendly/services/WorkspaceSound.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';

/// Account V2 opt-in, installation-local. No FCM requests in demo, web or staging.
/// FCM payloads only signal that the authenticated inbox has changed.
class WorkspacePush {
  static bool get supported=>!kIsWeb&&!StagingConfig.enabled&&!RestApiConfig.localDemo&&RestApiConfig.configured&&
    [TargetPlatform.android,TargetPlatform.iOS].contains(defaultTargetPlatform);
  static bool get soundSettingsAvailable=>kIsWeb||supported;
  static const _audibleChannel='qr_account_v2_default_v1',_silentChannel='qr_account_v2_silent_v1';
  static FlutterLocalNotificationsPlugin? _local;
  static Future<void>? _setupFuture;
  static StreamSubscription<RemoteMessage>? _foreground;
  static final _heard=<String>{};
  static String _key(String uid)=>'workspace_push_v1_$uid';
  static String _choiceKey(String uid)=>'workspace_push_choice_v1_$uid';
  static bool? _osAllowed;
  static bool _registeredLocally(String uid)=>GetStorage().read<bool>(_key(uid))==true;
  static bool explicitlyDisabled(String uid)=>GetStorage().read<String>(_choiceKey(uid))=='off';
  static bool consented(String uid)=>!explicitlyDisabled(uid)&&
    (GetStorage().read<String>(_choiceKey(uid))=='on'||_registeredLocally(uid));
  static bool optedIn(String uid)=>supported&&!explicitlyDisabled(uid)&&_registeredLocally(uid)&&_osAllowed!=false;
  static Future<bool> permissionGranted()async{
    if(!supported)return false;
    final granted=_allowed(await FirebaseMessaging.instance.getNotificationSettings());
    _osAllowed=granted;
    return granted;
  }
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

  static Future<void> _prepareNative()async{
    _setupFuture??=_setupNative();
    try{await _setupFuture;}catch(_){_setupFuture=null;rethrow;}
  }
  static Future<void> _setupNative()async{
    _local=await NotificationService.workspaceLocalNotifications();
    if(defaultTargetPlatform==TargetPlatform.android){
      final android=_local!.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if(android==null)throw StateError('Android notification channels unavailable');
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _audibleChannel,'QR Attendly · Sound',description:'Account V2 notifications with sound',
        importance:Importance.defaultImportance,playSound:true));
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _silentChannel,'QR Attendly · Silent',description:'Account V2 silent notifications',
        importance:Importance.defaultImportance,playSound:false,enableVibration:false));
    }else if(defaultTargetPlatform==TargetPlatform.iOS){
      // FCM must not also present its own foreground alert/sound.
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert:false,badge:false,sound:false);
    }
  }
  static Future<void> _playForeground(RemoteMessage message)async{
    if(message.data['type']!='qr_inbox')return;
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||!optedIn(uid)||WorkspaceSound.mode(uid)!='default')return;
    final id=message.messageId;
    if(id!=null&&!_heard.add(id))return;
    while(_heard.length>100){_heard.remove(_heard.first);}
    try{
      await _prepareNative();
      if(FirebaseAuth.instance.currentUser?.uid!=uid||!optedIn(uid)||WorkspaceSound.mode(uid)!='default')return;
      // One generic native alert in the foreground when sound is requested.
      // The authenticated inbox remains authoritative; no lesson details here.
      await _local!.show((id??message.hashCode.toString()).hashCode & 0x7fffffff,
        'QR Attendly',_language=='vi'?'Bạn có thông báo mới. Mở ứng dụng để xem.':
          'You have a new notification. Open the app to view it.',
        const NotificationDetails(
          android:AndroidNotificationDetails(_audibleChannel,'QR Attendly · Sound',
            importance:Importance.defaultImportance,priority:Priority.defaultPriority,playSound:true),
          iOS:DarwinNotificationDetails(presentAlert:false,presentBadge:false,presentSound:true,
            presentBanner:false,presentList:false)));
    }catch(_){ /* Playback is best-effort and must never break the inbox. */ }
  }
  static Future<void> _register(String uid,String token,{String? sound})async{
    requireAttendanceAccount(uid);
    await _prepareNative();
    requireAttendanceAccount(uid);
    final client=attendanceClient(uid);
    try{
      await client.pushDevice(token:token,register:true,language:_language,sound:sound??WorkspaceSound.mode(uid));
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
    _foreground??=FirebaseMessaging.onMessage.listen((message)=>unawaited(_playForeground(message)));
    _refresh??=FirebaseMessaging.instance.onTokenRefresh.listen((token){
      final uid=FirebaseAuth.instance.currentUser?.uid;
      if(uid==null||!consented(uid))return;
      unawaited(_serial(()async{
        if(FirebaseAuth.instance.currentUser?.uid==uid&&consented(uid)&&await permissionGranted()){
          await _register(uid,token);
          requireAttendanceAccount(uid);
          await GetStorage().write(_key(uid),true);
        }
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
    if(!await permissionGranted()){
      final settings=await FirebaseMessaging.instance.requestPermission(alert:true,badge:true,sound:true);
      _osAllowed=_allowed(settings);
      if(_osAllowed!=true)return false;
    }
    requireAttendanceAccount(uid);
    // Keep account consent even if APNs/FCM registration is temporarily
    // unavailable. Never repeat the consent dialog merely because a token is late.
    await GetStorage().write(_choiceKey(uid),'on');
    _listen();
    final token=await _token();
    if(token==null)return false;
    await _register(uid,token);
    requireAttendanceAccount(uid);
    await GetStorage().write(_key(uid),true);
    return true;
  });
  static Future<void> restore(String uid)=>_serial(()async{
    if(!supported||!consented(uid))return;
    requireAttendanceAccount(uid);
    if(!await permissionGranted())return;
    requireAttendanceAccount(uid);
    await GetStorage().write(_choiceKey(uid),'on');
    _listen();
    final token=await _token();
    if(token!=null){
      await _register(uid,token);
      requireAttendanceAccount(uid);
      await GetStorage().write(_key(uid),true);
    }
  });
  static Future<void> setSound(String uid,String mode)=>_serial(()async{
    if(!WorkspaceSound.modes.contains(mode))throw ArgumentError('Invalid sound preference');
    requireAttendanceAccount(uid);
    // When native push is already enabled, update the authenticated device
    // registration before acknowledging the setting in the UI.
    if(supported&&optedIn(uid)){
      final token=await _token();
      if(token==null)throw StateError('Push registration unavailable');
      await _register(uid,token,sound:mode);
    }
    requireAttendanceAccount(uid);
    await WorkspaceSound.save(uid,mode);
  });
  static Future<void> disable(String uid,{bool explicit=true})=>_serial(()async{
    if(!supported)return;
    final wasEnabled=_registeredLocally(uid)||_registeredUid==uid||consented(uid);
    // Signing out revokes the binding, not the user's saved consent.
    if(explicit){
      await GetStorage().write(_choiceKey(uid),'off');
    }else if(consented(uid)){
      await GetStorage().write(_choiceKey(uid),'on');
    }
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
