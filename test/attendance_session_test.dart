import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';

void main(){
  final id=List.filled(32,'a').join();
  Map<String,dynamic> round()=>{'schoolId':'demo-a','lessonId':'lesson-1','active':true,
    'serverNow':'2026-12-26T10:00:00Z','sessionId':id,'radius':50,
    'openedAt':'2026-12-26T10:00:00Z','lateAt':'2026-12-26T10:02:00Z',
    'expiresAt':'2026-12-26T10:05:00Z','qr':'qra1.$id.1.${List.filled(64,'b').join()}',
    'qrExpiresAt':'2026-12-26T10:00:20Z'};
  test('active response parses and checks scope and expiry',(){
    final data=AttendanceRound.fromJson(round(),expectedLesson:'lesson-1');
    expect(data.active,isTrue);expect(data.radius,50);
    expect(data.qrExpiresAt!.difference(data.serverNow).inSeconds,20);
    expect(()=>AttendanceRound.fromJson(round(),expectedLesson:'other'),throwsFormatException);
    expect(()=>AttendanceRound.fromJson({...round(),'qrExpiresAt':'2026-12-26T09:00:00Z'},
      expectedLesson:'lesson-1'),throwsFormatException);
  });
  test('inactive response is not rendered as an active QR',(){
    final data=AttendanceRound.fromJson({'lessonId':'lesson-1','active':false,
      'serverNow':'2026-12-26T10:00:00Z'},expectedLesson:'lesson-1');
    expect(data.active,isFalse);expect(data.qr,isNull);
  });
  test('student receipt distinguishes late and duplicate without trusting school data',(){
    final data={'lessonId':'lesson-1','lessonTitle':'Test','sessionId':id,'status':'late',
      'recordedAt':'2026-12-26T10:03:00Z','alreadyRecorded':true};
    final receipt=AttendanceCheckIn.fromJson(data,expectedLesson:'lesson-1');
    expect(receipt.status,'late');expect(receipt.alreadyRecorded,isTrue);
    expect(()=>AttendanceCheckIn.fromJson({...data,'status':'absent'}),throwsFormatException);
    expect(()=>AttendanceCheckIn.fromJson(data,expectedLesson:'other'),throwsFormatException);
  });
}
