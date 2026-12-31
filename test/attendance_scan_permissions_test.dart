import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/services/AttendanceScanPermissions.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AttendancePages.dart';

class FakeScanPermissions extends AttendanceScanPermissions{
  final List<String> calls=[];
  final String? cameraError,locationError;
  final bool android;
  FakeScanPermissions({this.cameraError,this.locationError,this.android=true});
  @override bool get supportsCamera=>true;
  @override Future<bool> alreadyGranted()async=>false;
  @override bool get nativeCameraPermission=>android;
  @override Future<void> camera()async{
    calls.add('camera');
    if(cameraError!=null)throw QrApiException(cameraError!);
  }
  @override Future<void> location({bool request=true})async{
    calls.add('location');
    if(locationError!=null)throw QrApiException(locationError!);
  }
}
final qr='qra1.${List.filled(32,'a').join()}.123.${List.filled(64,'b').join()}';
Widget app(AttendanceStudentPage page)=>GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
  home:Scaffold(body:Builder(builder:(context)=>TextButton(
    onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page)),
    child:const Text('Open scan')))));
final permissionDialog=find.byKey(const Key('v2-scan-permission-allow'));
Future<void> open(WidgetTester tester,AttendanceStudentPage page)async{
  await tester.pumpWidget(app(page));
  await tester.tap(find.text('Open scan'));
  await tester.pumpAndSettle();
  expect(permissionDialog,findsOneWidget);
  await tester.tap(permissionDialog);await tester.pumpAndSettle();
}
AttendanceCheckIn receipt()=>AttendanceCheckIn(lessonId:'lesson',lessonTitle:'Synthetic lesson',sessionId:'session',
  status:'present',recordedAt:DateTime.utc(2026,12,30),alreadyRecorded:false);
void main(){
  test('QR grammar matches server and rejects malformed or trailing data',(){
    expect(validAttendanceQr(qr),isTrue);
    for(final bad in ['qra1.test',qr+'\n',qr.replaceFirst('a','A'),qr.replaceFirst('.123.','.nan.'),'']){
      expect(validAttendanceQr(bad),isFalse);
    }
  });
  testWidgets('declining the V2 permission explanation calls no device permission or API',(tester)async{
    final perms=FakeScanPermissions();
    await tester.pumpWidget(app(AttendanceStudentPage(uid:'fixture',schoolId:'fixture',permissions:perms,
      previewBuilder:(_,__,___)=>throw StateError('No preview before consent'),
      submitForTest:(_,__,___)async=>throw StateError('No check-in before consent'))));
    await tester.tap(find.text('Open scan'));await tester.pumpAndSettle();
    expect(perms.calls,isEmpty);
    await tester.tap(find.byKey(const Key('v2-scan-permission-deny')));await tester.pumpAndSettle();
    expect(find.text('Open scan'),findsOneWidget);expect(perms.calls,isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();Get.reset();
  });
  for(final failure in ['CAMERA_DENIED','CAMERA_PERMANENTLY_DENIED','LOCATION_DENIED','LOCATION_PERMANENTLY_DENIED']){
    testWidgets('permission refusal returns to previous action: $failure',(tester)async{
      final permission=FakeScanPermissions(cameraError:failure.startsWith('CAMERA')?failure:null,
        locationError:failure.startsWith('LOCATION')?failure:null);
      var previews=0,submissions=0;
      await open(tester,AttendanceStudentPage(uid:'fixture',schoolId:'fixture',permissions:permission,
        previewBuilder:(_,__,___){previews++;return const SizedBox();},
        submitForTest:(_,__,___)async{submissions++;return receipt();}));
      expect(find.text('Open scan'),findsOneWidget);
      expect(find.byType(SnackBar),findsOneWidget);
      expect(permission.calls,failure.startsWith('CAMERA')?['camera']:['camera','location']);
      expect(previews,0);expect(submissions,0);
      await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();Get.reset();
    });
  }
  testWidgets('opens directly, invalid code never submits, rapid duplicate waits for confirmed receipt',(tester)async{
    final permissions=FakeScanPermissions();
    final pending=Completer<AttendanceCheckIn>();
    ValueChanged<String>? capture;
    var submits=0;
    await open(tester,AttendanceStudentPage(uid:'fixture',schoolId:'fixture',permissions:permissions,
      previewBuilder:(code,error,ready){capture=code;return const Center(child:Text('Fake camera'));},
      submitForTest:(code,demo,active)async{expect(code,qr);expect(demo,isFalse);expect(active(),isTrue);submits++;return pending.future;}));
    expect(permissions.calls,['camera','location']);expect(find.text('Fake camera'),findsOneWidget);
    capture!('bad');await tester.pump();expect(submits,0);
    capture!(qr);capture!(qr);await tester.pump();
    expect(submits,1);expect(find.text('Synthetic lesson'),findsNothing);
    expect(find.byKey(const Key('v2-confirmed-receipt')),findsNothing);
    pending.complete(receipt());await tester.pumpAndSettle();
    expect(find.text('Synthetic lesson'),findsOneWidget);expect(find.text('Fake camera'),findsNothing);
    expect(find.byKey(const Key('v2-confirmed-receipt')),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();Get.reset();
  });
  testWidgets('browser-owned camera is gated until location permission succeeds',(tester)async{
    final perms=FakeScanPermissions(android:false);
    ValueChanged<String>? capture;VoidCallback? ready;var submissions=0;
    // No pumpAndSettle while the permission waiting spinner animates.
    await tester.pumpWidget(app(AttendanceStudentPage(uid:'fixture',schoolId:'fixture',permissions:perms,
      previewBuilder:(code,error,onReady){capture=code;ready=onReady;return const SizedBox();},
      submitForTest:(_,__,___)async{submissions++;return receipt();})));
    await tester.tap(find.text('Open scan'));await tester.pumpAndSettle();
    await tester.tap(permissionDialog);await tester.pump();await tester.pump(const Duration(milliseconds:500));await tester.pump();
    expect(perms.calls,['camera']);expect(capture,isNotNull);
    capture!(qr);await tester.pump();expect(submissions,0);
    ready!();await tester.pumpAndSettle();expect(perms.calls,['camera','location']);
    capture!(qr);await tester.pumpAndSettle();expect(submissions,1);
    await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();Get.reset();
  });
}
