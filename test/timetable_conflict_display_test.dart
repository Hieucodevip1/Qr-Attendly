import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';

Map<String,dynamic> row(String id,String title,String start,String end,{String status='scheduled'}) =>
  {'id':id,'title':title,'room':'Demo room','startAt':start,'endAt':end,'status':status};

Map<String,dynamic> fixture() => {
  'schoolId':'demo-k46-school','role':'student','source':'demo',
  'weekStart':'2026-08-31','weekEnd':'2026-09-07','timeZone':'Asia/Ho_Chi_Minh',
  'serverNow':'2026-08-31T00:05:00Z',
  'items':[row('normal','Confirmed','2026-08-31T02:00:00Z','2026-08-31T03:00:00Z')],
  'reviewItems':[
    row('held1','Course A','2026-08-31T00:00:00Z','2026-08-31T01:40:00Z',status:'pending_review'),
    row('held2','Course B','2026-08-31T00:30:00Z','2026-08-31T02:00:00Z',status:'pending_review'),
  ],
};

ApiSchedule parse(Map<String,dynamic> data)=>ApiSchedule.fromJson(data,
  expectedSchool:'demo-k46-school',expectedRole:'student');

void main(){
  test('quarantined rows are displayed but never become operational sessions',(){
    final result=parse(fixture());
    expect(result.sessions.map((r)=>r.id),['normal']);
    expect(result.reviewSessions.map((r)=>r.id),['held1','held2']);
    expect(result.displaySessions.length,3);
    expect(result.reviewSessions.every((r)=>r.pendingReview&&r.attendance==null&&r.studentAttendance==null),isTrue);
    expect(result.conflictingTitles(result.reviewSessions[0]),['Course B']);
    expect(result.conflictingTitles(result.reviewSessions[1]),['Course A']);
    expect(result.conflictingTitles(result.sessions[0]),isEmpty); // touching boundaries never overlap
  });
  test('a malformed review lane cannot hide verified timetable',(){
    final raw=fixture();
    raw['reviewItems']=[row('normal','Invalid duplicate','2026-08-31T02:00:00Z','2026-08-31T03:00:00Z',status:'pending_review')];
    final result=parse(raw);
    expect(result.sessions.length,1);expect(result.reviewSessions,isEmpty);expect(result.reviewUnavailable,isTrue);
    raw['items']=raw['reviewItems'];
    expect(()=>parse(raw),throwsFormatException);
  });
  testWidgets('both overlapping lessons show peer warnings and cannot open attendance or session actions',(tester)async{
    final data=parse(fixture());
    Get.testMode=true;
    await tester.pumpWidget(GetMaterialApp(
      translations:AppTranslations(),locale:const Locale('vi','VN'),
      home:Scaffold(body:SingleChildScrollView(child:SchoolWeekSchedule(
        schedule:data,weekOffset:1,onWeekChanged:(_){},onRefresh:(){},
        accountUid:'fixture-student',now:DateTime.utc(2026,8,31,0,5),
      ))),
    ));
    await tester.pump();
    expect(find.text('Course A'),findsOneWidget);
    expect(find.text('Course B'),findsOneWidget);
    expect(find.byKey(const ValueKey('tt-conflict-held1')),findsOneWidget);
    expect(find.byKey(const ValueKey('tt-conflict-held2')),findsOneWidget);
    final warnA=tester.widget<Text>(find.byKey(const ValueKey('tt-conflict-held1')));
    final warnB=tester.widget<Text>(find.byKey(const ValueKey('tt-conflict-held2')));
    expect(warnA.data,contains('Course B'));expect(warnB.data,contains('Course A'));
    for(final id in ['held1','held2']){
      final card=tester.widget<InkWell>(find.byKey(ValueKey('tt-session-$id')));
      expect(card.onTap,isNull);
      expect(find.byKey(ValueKey('tt-attendance-$id')),findsNothing);
      expect(find.byKey(ValueKey('tt-student-status-$id')),findsNothing);
    }
    final normal=tester.widget<InkWell>(find.byKey(const ValueKey('tt-session-normal')));
    expect(normal.onTap,isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
