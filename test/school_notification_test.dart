import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';

Map<String,dynamic> row({String type='attendance_open',bool canScan=true,bool read=false})=>{
  'id':List.filled(64,'a').join(),'type':type,'lessonId':'demo-01','lessonTitle':'Demo Course',
  'createdAt':'2026-12-27T02:00:00Z','expiresAt':'2026-12-27T02:05:00Z','read':read,'canScan':canScan,
};
Map<String,dynamic> inbox(Map<String,dynamic> item,{String role='student'})=>{
  'schoolId':'demo-api-school','role':role,'items':[item],
  'remindersEnabled':false,'schoolRemindersEnabled':true,'unread':1,'truncated':false,
};
void main(){
  test('scope and read count, scan expires locally even without new response',(){
    final data=SchoolInbox.fromJson(inbox(row()),schoolId:'demo-api-school',role:'student');
    expect(data.unread,1);
    expect(data.items.single.scanAvailable(DateTime.parse('2026-12-27T02:04:00Z')),isTrue);
    expect(data.items.single.scanAvailable(DateTime.parse('2026-12-27T02:05:00Z')),isFalse);
    expect(SchoolInbox.fromJson(inbox(row(read:true)),schoolId:'demo-api-school',role:'student').unread,0);
    expect(()=>SchoolInbox.fromJson(inbox(row()),schoolId:'other-school',role:'student'),throwsFormatException);
  });
  test('role mismatch, invalid type, bad identifier and missing expiry are rejected',(){
    expect(()=>SchoolInbox.fromJson(inbox(row(type:'lesson_reminder')),schoolId:'demo-api-school',role:'student'),throwsFormatException);
    expect(()=>SchoolNotification.fromJson(row(type:'unknown')),throwsFormatException);
    expect(()=>SchoolNotification.fromJson({...row(),'id':'../wrong'}),throwsFormatException);
    expect(()=>SchoolNotification.fromJson({...row(),'expiresAt':null}),throwsFormatException);
    expect(SchoolNotification.fromJson(row(type:'leave_approved')).canScan,isFalse);
  });
  test('schedule reminder is permitted for both roles without a scan action',(){
    final notice={...row(type:'schedule_reminder'),
      'lessonStartAt':'2026-12-27T02:10:00Z','lessonSectionCode':'CS101-01'};
    for(final role in ['student','lecturer']){
      final data=SchoolInbox.fromJson({...inbox(notice,role:role),'reminderMinutes':15,
        'openReminderEnabled':false},schoolId:'demo-api-school',role:role);
      expect(data.reminderMinutes,15);
      expect(data.openReminderEnabled,isFalse);
      expect(data.items.single.canScan,isFalse);
      expect(data.items.single.lessonSectionCode,'CS101-01');
      expect(data.items.single.lessonStartAt,DateTime.utc(2026,12,27,2,10));
    }
    expect(()=>SchoolNotification.fromJson(row(type:'schedule_reminder')),throwsFormatException);
  });
  test('lesson reminder settings validate exact occurrence and booleans',(){
    final data=<String,dynamic>{'lessonId':'demo-01','classScoped':true,'classEnabled':false,
      'remindersEnabled':true,'schoolRemindersEnabled':true,'reminderMinutes':10};
    expect(LessonReminderSettings.fromJson(data,lessonId:'demo-01').classEnabled,isFalse);
    expect(()=>LessonReminderSettings.fromJson(data,lessonId:'other'),throwsFormatException);
    expect(()=>LessonReminderSettings.fromJson({...data,'reminderMinutes':7},lessonId:'demo-01'),throwsFormatException);
  });
  test('bulk responses and exact undo receipts reject invalid counts and identifiers',(){
    final id=List.filled(64,'a').join(),operationId=List.filled(32,'b').join();
    final valid=<String,dynamic>{'count':1,'hasMore':false,'operationId':operationId,'ids':[id]};
    expect(InboxDeletion.fromJson(valid).ids,[id]);
    expect(InboxMutation.fromJson({'count':200,'hasMore':true}).hasMore,isTrue);
    expect(()=>InboxMutation.fromJson({'count':201,'hasMore':false}),throwsFormatException);
    expect(()=>InboxDeletion.fromJson({...valid,'count':2}),throwsFormatException);
    expect(()=>InboxDeletion.fromJson({...valid,'count':2,'ids':[id,id]}),throwsFormatException);
    expect(()=>InboxDeletion.fromJson({...valid,'operationId':'bad'}),throwsFormatException);
    expect(()=>InboxDeletion.fromJson({...valid,'ids':['../bad']}),throwsFormatException);
  });
}
