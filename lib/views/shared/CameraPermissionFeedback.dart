import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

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
