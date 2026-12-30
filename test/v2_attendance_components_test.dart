import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AttendanceV2Components.dart';

Widget harness(Widget child,{bool dark=false})=>GetMaterialApp(
  translations:AppTranslations(),locale:const Locale('en','US'),
  theme:ThemeData(brightness:dark?Brightness.dark:Brightness.light),
  builder:(context,content)=>MediaQuery(data:MediaQuery.of(context).copyWith(
    textScaler:const TextScaler.linear(1.8)),child:content!),
  home:Scaffold(body:ListView(padding:const EdgeInsets.all(16),children:[child])),
);

void main(){
  test('attendance countdown is nonnegative and uses minutes and seconds',(){
    expect(attendanceCountdown(272),'04:32');
    expect(attendanceCountdown(600),'10:00');
    expect(attendanceCountdown(-4),'00:00');
  });
  test('lesson count snapshot counts present and late, not excused or pending',(){
    final roster=AttendanceRoster.fromJson({
      'schoolId':'fixture-school','lessonId':'fixture-lesson','title':'Synthetic lesson','room':'A1',
      'startAt':'2026-12-30T01:00:00Z','endAt':'2026-12-30T02:00:00Z',
      'timeZone':'Asia/Ho_Chi_Minh','canCorrect':true,
      'students':[
        for(var i=0;i<AttendanceRecord.statuses.length;i++)
          {'studentUid':'fixture-$i','name':'Synthetic $i','status':AttendanceRecord.statuses[i],
            'method':'automatic','revision':0}
      ],
    },schoolId:'fixture-school',lessonId:'fixture-lesson');
    final summary=AttendanceLessonSnapshot.fromRoster(roster,receivedAt:DateTime.utc(2026,12,30));
    expect(summary.checkedIn,2);
    expect(summary.total,6);
  });
  for(final dark in [false,true]){
    testWidgets('dynamic QR removes expired token on narrow screen (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,640);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final token='qra1.${List.filled(32,'a').join()}.123.${List.filled(64,'b').join()}';
      var refreshed=0;
      await tester.pumpWidget(harness(AttendanceDynamicQrCard(token:token,remainingSeconds:272,
        qrSeconds:13,onRefresh:()=>refreshed++),dark:dark));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('v2-active-qr')),findsOneWidget);
      expect(find.text('04:32'),findsOneWidget);
      final refresh=find.byKey(const Key('v2-qr-refresh'));
      await tester.scrollUntilVisible(refresh,90);
      await Scrollable.ensureVisible(tester.element(refresh),alignment:.5);
      await tester.pumpAndSettle();
      expect(refresh.hitTestable(),findsOneWidget);
      await tester.tap(refresh.hitTestable());
      expect(refreshed,1);
      await tester.pumpWidget(harness(AttendanceDynamicQrCard(token:token,remainingSeconds:258,
        qrSeconds:0),dark:dark));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('v2-active-qr')),findsNothing);
      expect(find.byKey(const Key('v2-qr-unavailable')),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('summary never displays fake zero when unavailable',(tester)async{
    await tester.pumpWidget(harness(const AttendanceSnapshotCard(loading:false,failed:true)));
    await tester.pumpAndSettle();
    expect(find.text('—'),findsNWidgets(2));
    expect(find.text('0'),findsNothing);
    await tester.pumpWidget(harness(AttendanceSnapshotCard(loading:false,failed:false,
      snapshot:AttendanceLessonSnapshot(checkedIn:0,total:9,receivedAt:DateTime.utc(2026,12,30)))));
    await tester.pumpAndSettle();
    expect(find.text('0'),findsOneWidget);
    expect(find.text('9'),findsOneWidget);
  });
  testWidgets('scan frame never claims ready before permission state',(tester)async{
    await tester.pumpWidget(harness(const AttendanceScanFrame(ready:false,preview:SizedBox())));
    await tester.pump();
    expect(find.text('Camera ready'),findsNothing);
    await tester.pumpWidget(harness(const AttendanceScanFrame(ready:true,preview:SizedBox())));
    await tester.pumpAndSettle();
    expect(find.text('Camera ready'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('receipt shows actual confirmed late status and lesson',(tester)async{
    await tester.pumpWidget(harness(AttendanceReceiptCard(receipt:AttendanceCheckIn(
      lessonId:'fixture-lesson',lessonTitle:'Synthetic lesson',sessionId:'fixture-session',
      status:'late',recordedAt:DateTime.utc(2026,12,30),alreadyRecorded:true),
      onAgain:(){},onDone:(){})));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('v2-confirmed-receipt')),findsOneWidget);
    expect(find.text('Late check-in'),findsOneWidget);
    expect(find.text('Synthetic lesson'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
