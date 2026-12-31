import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

/// Preflight checks are separate from acquiring coordinates. No location is
/// collected when a QR screen opens, and OS permission prompts are not repeated
/// when the relevant permission has already been granted.
class AttendanceScanPermissions {
  const AttendanceScanPermissions();
  bool get nativeCameraPermission=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;
  bool get supportsCamera=>kIsWeb||[TargetPlatform.android,TargetPlatform.iOS,
    TargetPlatform.macOS].contains(defaultTargetPlatform);

  /// Unknown browser/plugin state is deliberately treated as needing explanation.
  Future<bool> alreadyGranted() async {
    if(!nativeCameraPermission)return false;
    try{
      final camera=await Permission.camera.status;
      final location=await Geolocator.checkPermission();
      return camera.isGranted&&await Geolocator.isLocationServiceEnabled()&&
        (location==LocationPermission.whileInUse||location==LocationPermission.always);
    }catch(_){return false;}
  }

  Future<void> camera() async {
    if(!supportsCamera)throw const QrApiException('CAMERA_UNAVAILABLE');
    // Browser/iOS/macOS camera permission is managed by MobileScanner itself.
    if(!nativeCameraPermission)return;
    try {
      var status=await Permission.camera.status;
      if(status.isDenied)status=await Permission.camera.request();
      if(status.isPermanentlyDenied||status.isRestricted)
        throw const QrApiException('CAMERA_PERMANENTLY_DENIED');
      if(!status.isGranted)throw const QrApiException('CAMERA_DENIED');
    }on QrApiException {rethrow;}catch(_){throw const QrApiException('CAMERA_UNAVAILABLE');}
  }

  Future<void> location({bool request=true})async{
    try{
      if(!await Geolocator.isLocationServiceEnabled())throw const QrApiException('LOCATION_DISABLED');
      var permission=await Geolocator.checkPermission();
      if(request&&(permission==LocationPermission.denied||permission==LocationPermission.unableToDetermine))
        permission=await Geolocator.requestPermission();
      if(permission==LocationPermission.deniedForever)throw const QrApiException('LOCATION_PERMANENTLY_DENIED');
      if(permission!=LocationPermission.whileInUse&&permission!=LocationPermission.always){
        // Browsers without the Permissions API can report unableToDetermine.
        // The protected getCurrentPosition call will be the actual prompt;
        // no coordinates are collected at preflight.
        if(kIsWeb&&permission==LocationPermission.unableToDetermine)return;
        throw const QrApiException('LOCATION_DENIED');
      }
    }on QrApiException {rethrow;}catch(_){throw const QrApiException('LOCATION_UNAVAILABLE');}
  }
}

/// Match the server's token grammar without trusting the device clock, QR
/// contents, signature or lesson association. The server validates all of them.
bool validAttendanceQr(String value)=>value.length<=120&&
  RegExp(r'^qra1\.[a-f0-9]{32}\.\d{1,12}\.[a-f0-9]{64}$').firstMatch(value)?.group(0)==value;
