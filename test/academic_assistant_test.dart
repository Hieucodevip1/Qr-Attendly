import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AcademicAssistantPage.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';

AnalyticsReport fixture({bool complete=true,int unavailable=0}){
  const term=AnalyticsTerm(semester:'HK01',academicYear:'2026-2027');
  final report=AnalyticsReport(term);
  final totals=AnalyticsTotals(lessons:7+unavailable,unavailable:unavailable,
    counts:{'absent':2,'present':1,'late':1,'excused':1,'pending':1,'unrecorded':1});
  report.append(AnalyticsPage(meta:AnalyticsMeta(source:'demo',version:'1',warningPercent:80,
    minCounted:1,generatedAt:DateTime.utc(2026,12,28)),term:term,
    groups:[AnalyticsGroup(groupId:'a',courseCode:'SYN1',sectionCode:'SYN100',
      title:'Kiểm thử tự động',occurrenceId:'',totals:totals,students:{})],
    totals:totals,scanned:8,nextCursor:complete?null:'next'));
  return report;
}
class FailingAssistant extends AcademicAssistantService {
  FailingAssistant():super(uid:'synthetic',schoolId:'synthetic',role:'student');
  @override Future<AnalyticsTermCatalog> catalog({AnalyticsTermCatalog? previous,required bool Function() active}) async =>
    AnalyticsTermCatalog()..append(AnalyticsCatalog(meta:AnalyticsMeta(source:'demo',version:'1',
      warningPercent:80,minCounted:1,generatedAt:DateTime.utc(2026,12,28)),
      terms:[const AnalyticsTerm(semester:'HK01',academicYear:'2026-2027')]));
  @override Future<AcademicAnswer> answer({required String question,required bool vi,
    AnalyticsTerm? term,String course='',required bool Function() active,String? catalogVersion,void Function(int)? reportProgress}) async {
    throw StateError('Injected assistant outage');
  }
}

void main(){
  test('recognizes supported Vietnamese and English questions without guessing',(){
    expect(academicIntent('Tôi vắng bao nhiêu buổi?'),AcademicIntent.absent);
    expect(academicIntent('How many absences?'),AcademicIntent.absent);
    expect(academicIntent('Tôi vắng có phép bao nhiêu?'),AcademicIntent.excused);
    expect(academicIntent('Tỷ lệ điểm danh'),AcademicIntent.rate);
    expect(academicIntent('Hôm nay có mấy buổi dạy?'),AcademicIntent.today);
    expect(academicIntent('Lịch tuần này'),AcademicIntent.week);
    expect(academicIntent('Tôi vắng tuần trước?'),AcademicIntent.unsupported);
    expect(academicIntent('Sửa điểm danh'),AcademicIntent.unsupported);
  });
  test('only official absent count, not pending, excused or unrecorded',(){
    final answer=academicAttendanceAnswer(fixture(),intent:AcademicIntent.absent,role:'student',
      question:'Vắng môn Kiểm thử tự động bao nhiêu?',vi:true);
    expect(answer.available,isTrue);
    expect(answer.scope,contains('Kiểm thử tự động'));
    expect(answer.message,contains('Vắng không phép: 2 buổi'));
    expect(answer.message,contains('Chưa ghi nhận: 1'));
    final lecturer=academicAttendanceAnswer(fixture(),intent:AcademicIntent.absent,role:'lecturer',
      question:'How many absences?',vi:false);
    expect(lecturer.message,contains('2 student occurrences'));
  });
  test('missing data or an unclear subject never becomes a guessed count',(){
    for(final report in [fixture(complete:false),fixture(unavailable:1)]){
      expect(academicAttendanceAnswer(report,intent:AcademicIntent.absent,role:'student',
        question:'Vắng bao nhiêu?',vi:true).available,isFalse);
    }
    expect(academicAttendanceAnswer(fixture(),intent:AcademicIntent.absent,role:'student',
      question:'Vắng môn này bao nhiêu?',vi:true).available,isFalse);
  });
  test('schedule counts confirmed lessons separately from held/cancelled lessons',(){
    ApiScheduleSession session(String id,String status)=>ApiScheduleSession(
      id:id,title:'Synthetic',room:'R1',startAt:DateTime.utc(2026,12,28,1),
      endAt:DateTime.utc(2026,12,28,2),status:status);
    final result=academicScheduleAnswer(ApiSchedule(schoolId:'synthetic',role:'student',
      source:'demo',sessions:[session('a','scheduled'),session('b','cancelled')],
      reviewSessions:[session('c','pending_review')],timeZone:'Asia/Ho_Chi_Minh',
      weekStart:'2026-12-28',weekEnd:'2027-01-04'),
      intent:AcademicIntent.today,vi:true,now:DateTime.utc(2026,12,28,0));
    expect(result.available,isTrue);
    expect(result.message,contains('1 buổi đã xác nhận'));
    expect(result.message,contains('đang chờ kiểm tra: 1'));
  });
  test('read-only service sends only the authenticated term scope, never free text',()async{
    var calls=0;
    const term=AnalyticsTerm(semester:'HK01',academicYear:'2026-2027');
    final totals={
      'lessons':7,'cancelled':0,'makeups':0,'unavailable':0,
      'counts':{'absent':2,'present':1,'late':1,'excused':1,'pending':1,'unrecorded':1},
    };
    final service=AcademicAssistantService(uid:'synthetic',schoolId:'synthetic-school',
      role:'student',checkAccount:(uid)=>expect(uid,'synthetic'),
      clientFor:(uid)=>QrApiClient(baseUrl:'https://api.example.test',tokenProvider:(_)async=>'fixture',
        client:MockClient((request)async{
          calls++;
          expect(request.url.path,'/v1/schools/synthetic-school/analytics/report');
          expect(request.method,'POST');
          expect(request.headers['authorization'],'Bearer fixture');
          expect(jsonDecode(request.body),{'role':'student','term':term.toJson()});
          return http.Response(jsonEncode({
            'schoolId':'synthetic-school','role':'student','source':'demo','version':'1',
            'warningPercent':80,'minCounted':1,'generatedAt':'2026-12-28T00:00:00Z',
            'term':term.toJson(),'groups':[{'groupId':'g','courseCode':'SYN1',
              'sectionCode':'SYN100','title':'Synthetic course','occurrenceId':'',...totals}],
            'totals':totals,'scanned':7,'nextCursor':null,
          }),200);
        })));
    final answer=await service.answer(question:'Tôi vắng bao nhiêu buổi?',vi:true,term:term,active:()=>true);
    expect(calls,1);
    expect(answer.message,contains('Vắng không phép: 2 buổi'));
    expect((await service.answer(question:'Sửa điểm danh',vi:true,active:()=>true)).available,isFalse);
    expect(calls,1);
  });
  testWidgets('assistant failure shows an isolated retryable result, not invented data', (tester)async{
    tester.view.physicalSize=const Size(800,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(GetMaterialApp(locale:const Locale('vi','VN'),
      home:AcademicAssistantPage(service:FailingAssistant(),schoolName:'Synthetic School')));
    await tester.pumpAndSettle();
    final field=find.byKey(const Key('academic-assistant-question'));
    await tester.ensureVisible(field);
    await tester.enterText(field,'Tôi vắng bao nhiêu buổi?');
    final ask=find.byKey(const Key('academic-assistant-ask'));
    await tester.ensureVisible(ask);
    await tester.tap(ask);
    await tester.pumpAndSettle();
    expect(find.textContaining('Không có số liệu nào được suy đoán'),findsOneWidget);
    expect(tester.widget<FilledButton>(ask).onPressed,isNotNull);
    // Input is always available while filters are moved behind the header.
    final filters=find.byKey(const Key('qiri-filters'));
    expect(find.byType(DropdownButtonFormField<String>),findsNothing);
    await tester.tap(filters);await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>),findsOneWidget);
    await tester.tap(filters);await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>),findsNothing);
    await tester.tap(find.byKey(const Key('qiri-settings-open')));await tester.pumpAndSettle();
    final remove=find.byKey(const Key('qiri-clear-conversation'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);await tester.pumpAndSettle();
    expect(find.text('Xóa lịch sử hội thoại?'),findsOneWidget);
    await tester.tap(find.text('Xóa'));await tester.pumpAndSettle();
    await tester.pageBack();await tester.pumpAndSettle();
    expect(find.textContaining('Không có số liệu nào được suy đoán'),findsNothing);

    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
