import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';

void main(){
  Map<String,dynamic> sample(String status)=>{'status':status,'method':'automatic','revision':0};
  test('weekly attendance counts only known attendance results',(){
    final records=AttendanceRecord.statuses.map((s)=>AttendanceRecord.fromJson(sample(s)));
    final counts=attendanceCounts(records);
    expect(counts['excused'],1);
    expect(attendanceRate(counts),67);
    expect(attendanceRate(attendanceCounts([AttendanceRecord.fromJson(sample('pending'))])),isNull);
  });
  test('record DTO rejects malformed status and weekly scope mismatch',(){
    expect(()=>AttendanceRecord.fromJson(sample('unknown')),throwsFormatException);
    expect(()=>AttendanceWeek.fromJson({'schoolId':'wrong','role':'student'},schoolId:'school-a',role:'student'),
      throwsFormatException);
  });
  test('manual audit preserves previous and new status',(){
    final entry=AttendanceAudit.fromJson({'revision':1,'previousStatus':'absent','status':'excused',
      'reason':'Approved leave','changedBy':'teacher','changedAt':'2026-12-27T02:00:00Z'});
    expect(entry.previousStatus,'absent');
    expect(entry.status,'excused');
  });
}
