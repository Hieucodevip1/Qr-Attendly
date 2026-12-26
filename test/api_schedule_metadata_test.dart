import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';

void main() {
  final base = <String,dynamic>{'id':'s','title':'Demo','room':'A1',
    'startAt':'2026-12-21T02:00:00Z','endAt':'2026-12-21T04:00:00Z'};
  test('legacy timetable is readable without fabricated metadata',(){
    final row=ApiScheduleSession.fromJson(base);
    expect(row.lecturerName,isEmpty);
    expect(row.credits,isNull);
    expect(row.periodStart,isNull);
    expect(row.academicWeek,isNull);
  });
  test('extended timetable preserves metadata and numeric fields',(){
    final row=ApiScheduleSession.fromJson({...base,'lecturerName':'Demo Lecturer',
      'academicYear':'2026-2027','semester':'HK1','sectionCode':'IT101-05',
      'classCode':'IT01','groupCode':'05','credits':3.5,'academicWeek':18,'periodStart':1,'periodEnd':2});
    expect(row.sectionCode,'IT101-05');
    expect(row.groupCode,'05');
    expect(row.credits,3.5);
    expect(row.periodStart,1);
    expect(row.periodEnd,2);
    expect(row.academicWeek,18);
    expect(row.lecturerName,'Demo Lecturer');
  });
  test('invalid optional types and out-of-range numbers do not crash legacy display',(){
    final row=ApiScheduleSession.fromJson({...base,'lecturerName':42,'credits':'3',
      'academicWeek':99,'periodStart':4,'periodEnd':2});
    expect(row.lecturerName,isEmpty);
    expect(row.credits,isNull);
    expect(row.academicWeek,isNull);
    expect(row.periodStart,isNull);
    expect(row.periodEnd,isNull);
  });
  test('student status is optional and uses server time without inventing results',(){
    final active=ApiScheduleSession.fromJson({...base,'studentAttendance':{
      'status':'pending','hasRounds':true,'activeUntil':'2026-12-21T02:05:00Z'}});
    final now=DateTime.utc(2026,12,21,2,1);
    String state(ApiScheduleSession row,DateTime time)=>row.studentAttendance!.displayStatus(
      time,startAt:row.startAt,endAt:row.endAt);
    expect(state(active,now),'open');
    expect(state(active,DateTime.utc(2026,12,21,2,5)),'closed');
    final waiting=ApiScheduleSession.fromJson({...base,'studentAttendance':{'status':'pending','hasRounds':false}});
    expect(state(waiting,DateTime.utc(2026,12,21,1)),'upcoming');
    expect(state(waiting,now),'waiting');
    expect(state(waiting,DateTime.utc(2026,12,21,4)),'awaiting');
    for(final status in ['present','late','absent','excused','unrecorded']){
      final row=ApiScheduleSession.fromJson({...base,'studentAttendance':{'status':status,'hasRounds':true}});
      expect(state(row,now),status);
    }
    expect(ApiScheduleSession.fromJson({...base,'studentAttendance':{'status':'bad','hasRounds':true}}).studentAttendance,isNull);
    expect(ApiScheduleSession.fromJson({...base,'studentAttendance':{
      'status':'pending','hasRounds':false,'activeUntil':'2026-12-21T02:05:00Z'}}).studentAttendance,isNull);
    final schedule=ApiSchedule.fromJson({'schoolId':'demo-a','role':'student','source':'demo',
      'items':[base],'serverNow':'2026-12-21T02:01:00Z'},expectedSchool:'demo-a',expectedRole:'student');
    expect(schedule.serverNow,now);
  });

}
