import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

const school='synthetic-school';
const current=AnalyticsTerm(semester:'HK01',academicYear:'2026-2027');
const archive=AnalyticsTerm(semester:'HK02',academicYear:'2025-2026');
const future=AnalyticsTerm(semester:'HK02',academicYear:'2026-2027');
Map<String,dynamic> meta(String role,{String version='1:80',String source='manual'})=>{
  'schoolId':school,'role':role,'source':source,'version':version,'warningPercent':80,'minCounted':3,
  'timeZone':'Asia/Ho_Chi_Minh','generatedAt':'2026-12-29T17:00:00Z',
};
Map<String,dynamic> window(AnalyticsTerm term,String first,String last,{String kind='observed'})=>{
  'term':term.toJson(),'kind':kind,'firstDay':first,'lastDay':last,
};
Map<String,dynamic> catalog(List<AnalyticsTerm> terms,List<Map<String,dynamic>> windows,{
  String? cursor,String version='1:80',String source='manual',
})=>{
  ...meta('student',version:version,source:source),'today':'2026-12-30',
  'terms':terms.map((t)=>t.toJson()).toList(),'termWindows':windows,'nextCursor':cursor,
};
AnalyticsCatalog page(Map<String,dynamic> json)=>AnalyticsCatalog.fromJson(json,school,'student');
AcademicAssistantService service(String role,Future<http.Response> Function(http.Request) request,{
  void Function(String)? checkAccount,
})=>AcademicAssistantService(uid:'synthetic',schoolId:school,role:role,
  checkAccount:checkAccount??(_){},
  clientFor:(_)=>QrApiClient(baseUrl:'https://api.example.test',tokenProvider:(_)async=>'synthetic-token',client:MockClient(request)));
http.Response response(Map<String,dynamic> data)=>http.Response(jsonEncode(data),200);

void main(){
  test('the shared catalog merges recurring term IDs and chooses the current local-date range, not the first (future) term',(){
    final result=AnalyticsTermCatalog();
    result.append(page(catalog([future,current],[window(future,'2027-02-01','2027-06-01'),
      window(current,'2026-11-02','2027-01-20')],cursor:'page-1')));
    expect(result.complete,isFalse);
    expect(result.status(current),'unknown');
    result.append(page(catalog([current,archive],[window(current,'2026-08-31','2026-11-01'),
      window(archive,'2026-01-05','2026-06-01')])),requestedCursor:'page-1');
    expect(result.complete,isTrue);
    expect(result.terms.length,3);
    expect(result.windows[current.key]!.firstDay,'2026-08-31');
    expect(result.windows[current.key]!.lastDay,'2027-01-20');
    expect(result.recommended!.key,current.key);
    expect(result.status(current),'current');
    expect(result.status(archive),'past');
    expect(result.status(future),'future');
    expect(result.previousTerm!.key,archive.key);
  });

  test('unknown dates, only past dates and overlaps are never labeled a unique current term',(){
    final past=AnalyticsTermCatalog()..append(page(catalog([archive],[window(archive,'2026-01-01','2026-06-01')])));
    expect(past.recommended!.key,archive.key);expect(past.status(archive),'past');
    final unknown=AnalyticsTermCatalog()..append(page(catalog([current],[])));
    expect(unknown.status(current),'unknown');
    final overlap=AnalyticsTermCatalog()..append(page(catalog([current,future],[
      window(current,'2026-08-01','2027-02-01'),window(future,'2026-12-01','2027-06-01')])));
    expect(overlap.status(current),'overlap');
    expect(overlap.currentCandidates.length,2);expect(overlap.previousTerm,isNull);
  });

  test('deduplication does not conceal invalid page cursors, changed versions, scope or contradictory dates',(){
    final state=AnalyticsTermCatalog()..append(page(catalog([current],[window(current,'2026-08-01','2027-01-01',kind:'configured')],cursor:'page-1')));
    expect(()=>state.append(page(catalog([current],[],cursor:'page-1')),requestedCursor:'page-1'),throwsFormatException);
    expect(()=>state.append(page(catalog([current],[],version:'2:80')),requestedCursor:'page-1'),throwsFormatException);
    expect(()=>state.append(page(catalog([current],[window(current,'2026-08-02','2027-01-01',kind:'configured')])),requestedCursor:'page-1'),throwsFormatException);
    expect(()=>page({...catalog([current],[]),'schoolId':'foreign-school'}),throwsFormatException);
    expect(()=>page(catalog([current,current],[])),throwsFormatException);
    expect(()=>page(catalog([current],[window(current,'2026-02-31','2027-01-01')])),throwsFormatException);
    expect(state.terms.length,1);
    expect(state.nextCursor,'page-1');
  });

  test('QIRI follows pages with the same version and merges duplicate terms, including beyond 600 sessions',()async{
    var calls=0;
    final assistant=service('student',(request)async{
      expect(request.url.path.endsWith('/analytics/terms'),isTrue);
      final data=jsonDecode(request.body) as Map;
      expect(data['role'],'student');
      if(calls>0){expect(data['cursor'],'cursor-$calls');expect(data['version'],'1:80');}
      calls++;
      return response(catalog([current,if(calls==6)archive],[
        window(current,'2026-09-01','2027-01-20'),if(calls==6)window(archive,'2025-09-01','2025-12-30'),
      ],cursor:calls==6?null:'cursor-$calls'));
    });
    final result=await assistant.catalog(active:()=>true);
    expect(calls,6);expect(result.complete,isTrue);
    expect(result.terms.length,2);
    expect(result.recommended!.key,current.key);
  });

  test('QIRI catalog can continue an exceptionally long history without restarting or guessing',()async{
    var calls=0;
    final assistant=service('student',(request)async{
      final data=jsonDecode(request.body) as Map;
      if(calls>0)expect(data['cursor'],'cursor-$calls');
      calls++;
      return response(catalog([current,if(calls==13)archive],[],
        cursor:calls==13?null:'cursor-$calls'));
    });
    final first=await assistant.catalog(active:()=>true);
    expect(calls,12);expect(first.complete,isFalse);
    final next=await assistant.catalog(previous:first,active:()=>true);
    expect(calls,13);expect(next.complete,isTrue);expect(next.terms.length,2);
  });

  for(final role in ['student','lecturer']){
    test('long $role report reads all 172 occurrences in the explicitly chosen older term',()async{
      var calls=0,progress=0;
      final size=role=='student'?16:4;
      final assistant=service(role,(request)async{
        expect(request.url.path.endsWith('/analytics/report'),isTrue);
        final data=jsonDecode(request.body) as Map;
        expect(data['term'],archive.toJson());expect(data['role'],role);expect(data['version'],'1:80');
        if(calls>0)expect(data['cursor'],'cursor-$calls');
        final n=(172-calls*size).clamp(0,size).toInt();
        calls++;
        final counts=emptyAnalyticsCounts()..['absent']=n;
        final totals={'lessons':n,'cancelled':0,'makeups':0,'unavailable':0,'counts':counts};
        return response({...meta(role),'term':archive.toJson(),'scanned':n,'totals':totals,
          'groups':[{'groupId':'group','courseCode':'CS1','sectionCode':role=='student'?'':'CS01',
            'title':'Synthetic course','occurrenceId':'',...totals,
            if(role=='lecturer')'students':[{'uid':'synthetic-student','name':'Demo','counts':counts}]}],
          'nextCursor':calls*size>=172?null:'cursor-$calls'});
      });
      final answer=await assistant.answer(question:'Vắng HK2 năm học 2025-2026 bao nhiêu?',vi:true,term:archive,
        catalogVersion:'1:80',active:()=>true,reportProgress:(n)=>progress=n);
      expect(calls,role=='student'?11:43);
      expect(progress,172);expect(answer.available,isTrue);expect(answer.message,contains('172'));
      expect(answer.scope,contains('2025-2026'));
    });
  }

  test('no finalized results does not imply zero absences, and HK1 is equivalent to HK01 in question text',(){
    final report=AnalyticsReport(current);
    final totals=AnalyticsTotals(lessons:2,counts:emptyAnalyticsCounts()..['pending']=2);
    report.append(AnalyticsPage(meta:AnalyticsMeta(source:'demo',version:'1',warningPercent:80,minCounted:3,
      generatedAt:DateTime.utc(2026,12,30)),term:current,groups:[],totals:totals,scanned:2));
    final answer=academicAttendanceAnswer(report,intent:AcademicIntent.absent,role:'student',question:'Vắng HK1 bao nhiêu?',vi:true);
    expect(answer.available,isFalse);expect(answer.message,contains('Chưa có kết quả điểm danh đã chốt'));
    expect(answer.message,isNot(contains('Vắng không phép: 0')));
  });

  test('revoked identity and canceled reports stop immediately and never answer from partial data',()async{
    var active=true,calls=0;
    final assistant=service('student',(request)async{
      calls++;active=false;
      final raw=emptyAnalyticsCounts();
      return response({...meta('student'),'term':current.toJson(),'groups':[],
        'totals':{'lessons':0,'cancelled':0,'makeups':0,'unavailable':0,'counts':raw},
        'scanned':1,'nextCursor':'another'});
    });
    await expectLater(assistant.answer(question:'Vắng bao nhiêu?',vi:true,term:current,active:()=>active),throwsStateError);
    expect(calls,1);
    final denied=service('student',(_)async=>http.Response(jsonEncode({'error':{'code':'MEMBERSHIP_REQUIRED'}}),403));
    await expectLater(denied.catalog(active:()=>true),throwsA(isA<QrApiException>()));
  });
}
