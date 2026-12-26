import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

void main(){
  test('attendance uses scoped POST and bearer auth, does not retry a write',() async {
    int calls=0;
    final client=QrApiClient(baseUrl:'https://example.test/qrApi',tokenProvider:(_)async=>'token',
      client:MockClient((request)async{
        calls++;
        expect(request.method,'POST');
        expect(request.url.path,'/qrApi/v1/schools/demo-a/attendance/open');
        expect(request.headers['Authorization'],'Bearer token');
        expect(jsonDecode(request.body),{'lessonId':'s'});
        return http.Response('{"error":{"code":"NOT_ASSIGNED"}}',403);
      }));
    addTearDown(client.close);
    await expectLater(client.attendance(schoolId:'demo-a',action:'open',data:{'lessonId':'s'}),
      throwsA(isA<QrApiException>().having((e)=>e.code,'code','NOT_ASSIGNED')));
    expect(calls,1);
  });
  test('different school result is rejected',() async {
    final client=QrApiClient(baseUrl:'https://example.test/qrApi',tokenProvider:(_)async=>'token',
      client:MockClient((_)async=>http.Response('{"schoolId":"other"}',200)));
    addTearDown(client.close);
    await expectLater(client.attendance(schoolId:'demo-a',action:'status',data:{'lessonId':'s'}),
      throwsFormatException);
  });
  test('leave API validates scope and sends authenticated school-scoped requests',() async {
    var calls=0;
    final client=QrApiClient(baseUrl:'https://example.test/qrApi',tokenProvider:(_)async=>'token',
      client:MockClient((request) async {
        calls++;
        expect(request.method,'POST');
        expect(request.url.path,'/qrApi/v1/schools/demo-a/leave/submit');
        expect(request.headers['Authorization'],'Bearer token');
        expect(jsonDecode(request.body),{'lessonId':'s','reason':'Family commitment'});
        return http.Response('{"schoolId":"demo-a","lessonId":"s","request":{"status":"pending"}}',200);
      }));
    addTearDown(client.close);
    await expectLater(client.leave(schoolId:'demo-a/other',action:'submit',data:{}),
      throwsA(isA<QrApiException>().having((e)=>e.code,'code','INVALID_SCOPE')));
    await expectLater(client.leave(schoolId:'demo-a',action:'unknown',data:{}),
      throwsA(isA<QrApiException>().having((e)=>e.code,'code','INVALID_SCOPE')));
    expect(calls,0);
    final response=await client.leave(schoolId:'demo-a',action:'submit',
      data:{'lessonId':'s','reason':'Family commitment'});
    expect(response['schoolId'],'demo-a');
    expect(calls,1);
  });
}
