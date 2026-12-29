import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/services/AttendanceScanPermissions.dart';

QrApiClient attendanceClient(String uid) {
  final auth = FirebaseAuth.instance;
  return QrApiClient(baseUrl:RestApiConfig.baseUrl, tokenProvider:(refresh) async {
    final user = auth.currentUser;
    if (uid.isEmpty || user?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    final token = await user!.getIdToken(refresh);
    if (auth.currentUser?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    return token;
  });
}

void requireAttendanceAccount(String uid) {
  if (uid.isEmpty || FirebaseAuth.instance.currentUser?.uid != uid) {
    throw const QrApiException('ACCOUNT_CHANGED');
  }
}

Future<Map<String,dynamic>> captureAttendanceLocation({required bool demo,bool requestPermission=true}) async {
  if (demo) {
    if (!RestApiConfig.localDemo) throw const QrApiException('INVALID_SCOPE');
    // Synthetic coordinates for local emulator tests only; never a GPS claim.
    return {'latitude':13.0,'longitude':109.0,'accuracy':5.0,'mocked':false};
  }
  await const AttendanceScanPermissions().location(request:requestPermission);
  final Position p;
  try{
    p=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(
      accuracy:LocationAccuracy.high,timeLimit:Duration(seconds:12)));
  }on PermissionDeniedException{
    throw const QrApiException('LOCATION_DENIED');
  }catch(_){throw const QrApiException('LOCATION_UNAVAILABLE');}
  return {'latitude':p.latitude,'longitude':p.longitude,'accuracy':p.accuracy,'mocked':p.isMocked};
}

/// Installation-scoped identifier; not an immutable hardware identifier.
/// The backend stores only a session-specific keyed digest.
Future<String> installationAttendanceId() async {
  final box=GetStorage();
  const key='attendance_installation_v1';
  final stored=box.read<String>(key);
  if (stored!=null && RegExp(r'^[a-f0-9]{64}$').hasMatch(stored)) return stored;
  final rng=Random.secure();
  final value=List.generate(32,(_)=>rng.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  await box.write(key,value);
  return value;
}

String attendanceError(Object error) {
  if (error is QrApiException) {
    const known={'LOCATION_DISABLED','LOCATION_DENIED','LOCATION_PERMANENTLY_DENIED','LOCATION_UNAVAILABLE','CAMERA_DENIED','CAMERA_PERMANENTLY_DENIED','CAMERA_UNAVAILABLE','LOW_ACCURACY','MOCKED_LOCATION',
      'OUTSIDE_RADIUS','WRONG_LESSON','NOT_ASSIGNED','MEMBERSHIP_REQUIRED','OUTSIDE_LESSON_WINDOW',
      'SESSION_ALREADY_OPEN','SESSION_CLOSED','SESSION_CHANGED','SESSION_UNAVAILABLE','QR_EXPIRED','EXTENSION_REASON_REQUIRED',
      'INVALID_QR','INVALID_ATTENDANCE','DEVICE_USED','UNAUTHENTICATED','ACCOUNT_CHANGED','LESSON_CANCELLED'};
    if(error.code=='TERM_ARCHIVED')return 'independentArchived'.tr;
    if(known.contains(error.code))return ('attErr_'+error.code).tr;
  }
  return 'attError'.tr;
}
