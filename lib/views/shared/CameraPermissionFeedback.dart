import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:geolocator/geolocator.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

/// MobileScanner owns the actual OS/browser permission request. On denial or
/// another startup failure, close the current scan route without submitting a
/// QR result. Never pop a newer route that may have opened meanwhile.
void returnFromCameraFailure(BuildContext context,MobileScannerException error){
  if(!context.mounted||ModalRoute.of(context)?.isCurrent!=true)return;
  final denied=error.errorCode==MobileScannerErrorCode.permissionDenied;
  final native=!kIsWeb&&[TargetPlatform.android,TargetPlatform.iOS].contains(defaultTargetPlatform);
  final messenger=ScaffoldMessenger.maybeOf(context);
  final navigator=Navigator.of(context);
  if(!navigator.canPop())return;
  navigator.pop();
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    content:Text((denied?(kIsWeb?'permissionCameraBrowserDenied':'permissionCameraDenied'):'permissionCameraUnavailable').tr),
    duration:const Duration(seconds:7),
    action:denied&&native?SnackBarAction(label:'permissionOpenSettings'.tr,
      onPressed:(){unawaited(openAppSettings().then<void>((_){}).catchError((Object _){}));}):null,
  ));
}

/// OS preflight failures close the scan route and return to the action that
/// opened it. Only permanent denial offers app settings; no repeated prompts.
void returnFromScanPermissionFailure(BuildContext context,QrApiException error){
  if(!context.mounted||ModalRoute.of(context)?.isCurrent!=true)return;
  final messenger=ScaffoldMessenger.maybeOf(context),navigator=Navigator.of(context);
  if(!navigator.canPop())return;
  final native=!kIsWeb&&[TargetPlatform.android,TargetPlatform.iOS].contains(defaultTargetPlatform);
  final settings=native&&(error.code.endsWith('PERMANENTLY_DENIED')||error.code=='LOCATION_DISABLED');
  navigator.pop();
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(content:Text(attendanceError(error)),duration:const Duration(seconds:7),
    action:settings?SnackBarAction(label:'permissionOpenSettings'.tr,onPressed:(){
      final future=error.code=='LOCATION_DISABLED'?Geolocator.openLocationSettings():openAppSettings();
      unawaited(future.then<void>((_){}).catchError((Object _){}));
    }):null));
}
