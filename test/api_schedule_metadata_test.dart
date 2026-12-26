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
}
