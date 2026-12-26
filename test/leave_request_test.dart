import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/LeaveRequest.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';

void main(){
  test('approved request DTO retains the review date and note',(){
    final req=LeaveRequest.fromJson({'status':'approved','reason':'Family commitment',
      'createdAt':'2026-12-27T02:00:00Z','reviewedAt':'2026-12-27T02:05:00Z',
      'reviewedBy':'teacher','reviewReason':'Accepted'});
    expect(req.status,'approved');
    expect(req.reviewReason,'Accepted');
    expect(req.reviewedAt!.difference(req.createdAt).inMinutes,5);
  });
  test('invalid request status and wrong roster scope are rejected',(){
    expect(()=>LeaveRequest.fromJson({'status':'fake','reason':'Testing'}),throwsFormatException);
    expect(()=>LeaveLessonDetail.fromJson({'schoolId':'wrong','role':'lecturer','lessonId':'lesson-1'},
      schoolId:'school-a',role:'lecturer',lessonId:'lesson-1'),throwsFormatException);
  });
  test('approved leave attendance method is valid and excluded from rate',(){
    final rec=AttendanceRecord.fromJson({'status':'excused','method':'leave','revision':0,
      'recordedAt':'2026-12-27T02:00:00Z'});
    expect(rec.method,'leave');
    expect(attendanceRate(attendanceCounts([rec])),isNull);
  });
}
