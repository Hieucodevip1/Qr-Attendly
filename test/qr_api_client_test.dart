import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_attendly/services/QrApiClient.dart';

String scheduleBody({String school = 'demo-a', String source = 'demo', bool withItems = true}) =>
    jsonEncode({
      'schoolId': school, 'role': 'student', 'source': source,
      'items': withItems ? [
        {'id':'s1','title':'Demo lesson','room':'A1',
          'startAt':'2026-12-26T01:00:00Z','endAt':'2026-12-26T02:00:00Z'}
      ] : [],
    });

void main() {
  test('API uses scoped path and bearer header without credential in URL', () async {
    final mock = MockClient((request) async {
      expect(request.url.path, '/qrApi/v1/schools/demo-a/schedule');
      expect(request.url.queryParameters, {'role':'student'});
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.url.toString(), isNot(contains('test-token')));
      return http.Response(scheduleBody(), 200);
    });
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async => 'test-token', client: mock);
    addTearDown(client.close);
    final schedule = await client.schedule(schoolId:'demo-a', role:'student');
    expect(schedule.demo, isTrue);
    expect(schedule.sessions.single.title, 'Demo lesson');
    expect(schedule.sessions.single.startAt.isUtc, isTrue);
  });

  test('401 causes a single token refresh and retry', () async {
    final refreshes = <bool>[];
    var requests = 0;
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (refresh) async { refreshes.add(refresh); return refresh ? 'new-token' : 'old-token'; },
      client: MockClient((request) async => ++requests == 1
          ? http.Response('{}', 401) : http.Response(scheduleBody(), 200)));
    addTearDown(client.close);
    await client.schedule(schoolId:'demo-a',role:'student');
    expect(refreshes, [false,true]);
    expect(requests,2);
  });

  test('a response for another school cannot enter the timetable', () async {
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async => 'test-token',
      client: MockClient((_) async => http.Response(scheduleBody(school:'other'), 200)));
    addTearDown(client.close);
    await expectLater(client.schedule(schoolId:'demo-a',role:'student'), throwsFormatException);
  });

  test('unconfigured is distinct from demo and has no fabricated rows', () async {
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async => 'test-token',
      client: MockClient((_) async => http.Response(scheduleBody(source:'unconfigured',withItems:false), 200)));
    addTearDown(client.close);
    final schedule = await client.schedule(schoolId:'demo-a',role:'student');
    expect(schedule.connected, isFalse);
    expect(schedule.sessions, isEmpty);
  });

  test('weekly manual schedule carries school time zone and offset', () async {
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async => 'token', client: MockClient((request) async {
        expect(request.url.queryParameters, {'role':'student','weekOffset':'1'});
        final body = jsonDecode(scheduleBody(source:'manual')) as Map<String, dynamic>;
        body.addAll({'timeZone':'Asia/Ho_Chi_Minh','weekStart':'2026-12-28','weekEnd':'2027-01-04'});
        return http.Response(jsonEncode(body), 200);
      }));
    addTearDown(client.close);
    final schedule = await client.schedule(schoolId:'demo-a',role:'student',weekOffset:1);
    expect(schedule.connected, isTrue);
    expect(schedule.demo, isFalse);
    expect(schedule.timeZone, 'Asia/Ho_Chi_Minh');
  });

  test('timetable preview is scoped POST and write is not automatically retried', () async {
    var calls = 0;
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async => 'token', client: MockClient((request) async {
        calls++;
        expect(request.method, 'POST');
        expect(request.url.path, '/qrApi/v1/schools/demo-a/timetable/preview');
        expect(jsonDecode(request.body), {'csv':'example','timeZone':'UTC'});
        return http.Response('{"error":{"code":"UNAUTHENTICATED"}}',401);
      }));
    addTearDown(client.close);
    await expectLater(client.timetable(schoolId:'demo-a',action:'preview',csv:'example',timeZone:'UTC'),
      throwsA(isA<QrApiException>()));
    expect(calls,1);
  });

  test('timetable accepts only safe school identifiers and actions', () async {
    var calls = 0;
    var tokens = 0;
    final client = QrApiClient(baseUrl:'https://example.test/qrApi',
      tokenProvider: (_) async { tokens++; return 'token'; },
      client: MockClient((request) async {
        calls++;
        expect(request.method, 'GET');
        expect(request.url.path, '/qrApi/v1/schools/demo-a/timetable/roster');
        return http.Response('{"schoolId":"demo-a","members":[]}',200);
      }));
    addTearDown(client.close);
    for (final schoolId in ['../demo-a', 'DEMO-A', '', 'a/b', 'demo-a?other']) {
      await expectLater(client.timetable(schoolId:schoolId,action:'roster'),
        throwsA(isA<QrApiException>()));
    }
    await expectLater(client.timetable(schoolId:'demo-a',action:'delete'),
      throwsA(isA<QrApiException>()));
    expect(calls,0);
    expect(tokens,0);
    final roster = await client.timetable(schoolId:'demo-a',action:'roster');
    expect(roster['members'], isEmpty);
    expect(calls,1);
    expect(tokens,1);
  });

  test('non-loopback HTTP is rejected before a token is requested', () {
    expect(() => QrApiClient(baseUrl:'http://example.test/qrApi',
      tokenProvider: (_) async => 'test-token'), throwsA(isA<QrApiException>()));
  });
}
