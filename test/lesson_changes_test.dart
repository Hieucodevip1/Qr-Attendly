import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';

void main(){
  final start=DateTime.utc(2026,12,28,2),end=DateTime.utc(2026,12,28,4);
  final base=<String,dynamic>{'id':'old','title':'Testing course','room':'A1',
    'startAt':start.toIso8601String(),'endAt':end.toIso8601String()};
  test('old lessons remain scheduled; cancellation and makeup are explicit',(){
    expect(ApiScheduleSession.fromJson(base).cancelled,isFalse);
    final row=ApiScheduleSession.fromJson({...base,'status':'cancelled','cancellationReason':'Teacher unavailable',
      'makeupLessonId':'makeup-01'});
    expect(row.cancelled,isTrue);
    expect(row.cancellationReason,'Teacher unavailable');
    expect(row.makeupLessonId,'makeup-01');
    final replacement=ApiScheduleSession.fromJson({...base,'id':'makeup-01','makeupOf':'old'});
    expect(replacement.isMakeup,isTrue);
  });
  test('important notices are valid student inbox events and never QR credentials',(){
    for(final type in ['lesson_cancelled','makeup_scheduled']){
      final row=<String,dynamic>{'id':List.filled(64,'b').join(),'type':type,'lessonId':'old','lessonTitle':'Testing',
        'createdAt':start.toIso8601String(),'lessonStartAt':start.toIso8601String(),'canScan':true,'read':false,
        'lessonRoom':'A1','changeReason':'Teacher unavailable'};
      final inbox=SchoolInbox.fromJson({'schoolId':'demo-a','role':'student','items':[row],
        'remindersEnabled':false,'schoolRemindersEnabled':true},schoolId:'demo-a',role:'student');
      expect(inbox.items.single.lessonChange,isTrue);
      expect(inbox.items.single.changeReason,'Teacher unavailable');
      expect(inbox.items.single.canScan,isFalse);
      expect(inbox.items.single.lessonRoom,'A1');
    }
  });
  for(final role in ['student','lecturer']){
    testWidgets('cancelled detail has no QR or leave action for $role',(tester)async{
      final row=ApiScheduleSession.fromJson({...base,'status':'cancelled','cancellationReason':'Teacher unavailable'});
      await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
        home:SchoolSessionDetail(session:row,schoolName:'Test school',role:role,timeLabel:'UTC',
          start:start,end:end,now:start,serverNow:start,schoolId:'demo-a',accountUid:'test')));
      await tester.pumpAndSettle();
      expect(find.text('Lesson cancelled'),findsOneWidget);
      expect(find.text('Teacher unavailable'),findsOneWidget);
      expect(find.text('QR attendance disabled'),findsOneWidget);
      expect(find.byKey(const Key('att-from-lesson')),findsNothing);
      expect(find.byKey(const Key('leave-from-lesson')),findsNothing);
      expect(find.byKey(const Key('rec-from-lesson')),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
