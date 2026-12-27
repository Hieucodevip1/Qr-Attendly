import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AttendanceAnalyticsExport.dart';

const term=AnalyticsTerm(semester:'HK1',academicYear:'2026-2027');
Map<String,int> counts({int present=0,int absent=0,int late=0,int pending=0})=>{
  'present':present,'late':late,'absent':absent,'excused':0,'pending':pending,'unrecorded':0,
};
Map<String,dynamic> page({required String role,required int present,required int absent,String? cursor,
  int unavailable=0,String version='1:80'}){
  final n=present+absent,values=counts(present:present,absent:absent);
  final totals=<String,dynamic>{'counts':values,'lessons':n+unavailable,'cancelled':0,'makeups':0,'unavailable':unavailable};
  return {'schoolId':'demo-a','role':role,'source':'manual','version':version,'warningPercent':80,'minCounted':3,
    'generatedAt':'2026-12-28T02:00:00Z','term':term.toJson(),'totals':totals,'scanned':n+unavailable,'nextCursor':cursor,
    'groups':[{'groupId':'group-1','courseCode':'CS101','sectionCode':role=='student'?'':'CS01',
      'title':'=FORMULA & <Title>','occurrenceId':'',...totals,
      if(role=='lecturer')'students':[{'uid':'alice','name':'=SUM(1,2) & Name','counts':values}]}]};
}
AnalyticsPage parsed(Map<String,dynamic> raw,String role)=>AnalyticsPage.fromJson(raw,'demo-a',role,term);

void main(){
  test('paged report sums the same class and student, and only final data is complete',(){
    final report=AnalyticsReport(term);
    final first=parsed(page(role:'lecturer',present:1,absent:0,cursor:'cursor-1'),'lecturer');
    report.append(first);
    expect(report.complete,isFalse);
    expect(()=>report.append(first),throwsFormatException);
    final second=parsed(page(role:'lecturer',present:0,absent:2),'lecturer');
    report.append(second,requestedCursor:'cursor-1');
    expect(report.complete,isTrue);
    expect(report.totals.counts['present'],1);
    expect(report.totals.counts['absent'],2);
    expect(report.totals.rate,33);
    expect(report.totals.warning(80,3),isTrue);
    expect(report.groups.values.single.students['alice']!.counted,3);
  });
  test('version, school, unexpected roster and incomplete lesson are handled safely',(){
    final report=AnalyticsReport(term)..append(parsed(page(role:'student',present:1,absent:0,cursor:'next'),'student'));
    final changed=parsed(page(role:'student',present:0,absent:1,version:'2:80'),'student');
    expect(()=>report.append(changed,requestedCursor:'next'),throwsFormatException);
    expect(()=>parsed({...page(role:'student',present:1,absent:0),'schoolId':'other'},'student'),throwsFormatException);
    final forged=page(role:'school_admin',present:1,absent:0);
    (forged['groups'] as List).single['students']=[{'uid':'unwanted','counts':counts()}];
    expect(()=>parsed(forged,'school_admin'),throwsFormatException);
    final unavailable=AnalyticsReport(term)..append(parsed(page(role:'student',present:0,absent:0,unavailable:1),'student'));
    expect(unavailable.totals.rate,isNull);
    expect(unavailable.totals.warning(80,3),isFalse);
  });
  test('actual Excel workbook has separate worksheets and never treats untrusted cells as formulas',(){
    final report=AnalyticsReport(term)..append(parsed(page(role:'lecturer',present:1,absent:2),'lecturer'));
    final bytes=buildAttendanceWorkbook(report,schoolId:'demo-a',role:'lecturer',schoolName:'Demo',tr:(k)=>k);
    final archive=ZipDecoder().decodeBytes(bytes);
    String contents(String path)=>utf8.decode(archive.findFile(path)!.content);
    expect(contents('[Content_Types].xml'),contains('spreadsheetml.sheet.main+xml'));
    expect(contents('xl/workbook.xml'),contains('name="Students"'));
    final sheet=contents('xl/worksheets/sheet2.xml');
    expect(sheet,contains('=SUM(1,2) &amp; Name'));
    expect(sheet,contains('t="inlineStr"'));
    expect(sheet, isNot(contains('<f>')));
    expect(sheet,contains('<v>33</v>'));
    expect(contents('xl/worksheets/sheet1.xml'),contains('&lt;Title&gt;'));
  });
  test('school representative report does not export a private roster; unfinished report cannot export',(){
    final report=AnalyticsReport(term)..append(parsed(page(role:'school_admin',present:2,absent:1),'school_admin'));
    final bytes=buildAttendanceWorkbook(report,schoolId:'demo-a',role:'school_admin',schoolName:'Demo',tr:(k)=>k);
    final archive=ZipDecoder().decodeBytes(bytes);
    expect(archive.findFile('xl/worksheets/sheet2.xml'),isNull);
    expect(()=>buildAttendanceWorkbook(AnalyticsReport(term),schoolId:'demo-a',role:'lecturer',
      schoolName:'Demo',tr:(k)=>k),throwsStateError);
  });
  test('REST client calls analytics and the inherited lesson-change endpoint with authenticated scope',()async{
    final seen=<String>[];
    final client=QrApiClient(baseUrl:'http://localhost:5001',tokenProvider:(_)async=>'idtoken',
      client:MockClient((request)async{
        seen.add(request.url.path);
        expect(request.headers['Authorization'],'Bearer idtoken');
        final body=jsonDecode(request.body) as Map<String,dynamic>;
        if(request.url.path.endsWith('/analytics/meta')){
          expect(body['role'],'student');
          return http.Response(jsonEncode({'schoolId':'demo-a','role':'student'}),200);
        }
        if(request.url.path.endsWith('/lesson-changes/cancel')){
          expect(body['lessonId'],'lesson-1');
          return http.Response(jsonEncode({'schoolId':'demo-a','status':'cancelled'}),200);
        }
        return http.Response(jsonEncode({'scope':'platform'}),200);
      }));
    await client.attendanceAnalytics(schoolId:'demo-a',role:'student',action:'meta');
    await client.lessonChange(schoolId:'demo-a',action:'cancel',data:{'lessonId':'lesson-1','reason':'Unavailable'});
    await client.platformAnalytics();
    expect(seen,['/v1/schools/demo-a/analytics/meta','/v1/schools/demo-a/lesson-changes/cancel','/v1/admin/analytics']);
    await expectLater(client.attendanceAnalytics(schoolId:'demo-a',role:'student',action:'policy',data:{'role':'school_admin'}),
      throwsA(isA<QrApiException>()));
    client.close();
  });

}
