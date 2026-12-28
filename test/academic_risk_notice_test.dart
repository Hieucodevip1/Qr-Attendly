import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';

Map<String,dynamic> notice()=>{'id':List.filled(64,'a').join(),'type':'academic_risk','lessonId':'lesson1',
  'lessonTitle':'Test course','createdAt':'2026-12-28T02:00:00Z','read':false,'canScan':false,
  'risk':{'percent':67,'threshold':80,'counted':3}};
Map<String,dynamic> inbox(String role)=>{'schoolId':'school-a','role':role,'remindersEnabled':true,
  'schoolRemindersEnabled':true,'items':[notice()]};
void main(){
  test('risk notification snapshot cannot open a QR scanner',(){
    final n=SchoolNotification.fromJson(notice());
    expect(n.riskPercent,67);
    expect(n.riskThreshold,80);
    expect(n.riskCounted,3);
    expect(n.scanAvailable(DateTime.utc(2026,12,28)),isFalse);
    expect(SchoolInbox.fromJson(inbox('student'),schoolId:'school-a',role:'student').items.single.type,'academic_risk');
    expect(()=>SchoolInbox.fromJson(inbox('lecturer'),schoolId:'school-a',role:'lecturer'),throwsFormatException);
  });
  test('rejects incomplete or inconsistent risk snapshot',(){
    expect(()=>SchoolNotification.fromJson({...notice(),'risk':{'percent':81,'threshold':80,'counted':3}}),throwsFormatException);
    expect(()=>SchoolNotification.fromJson({...notice(),'risk':{'percent':50,'threshold':80,'counted':2}}),throwsFormatException);
  });
}
