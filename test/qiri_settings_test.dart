import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/services/WorkspaceRefresh.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/QiriBubble.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';
import 'package:qr_attendly/views/shared/AcademicAssistantPage.dart';

void main(){
  test('concurrent refresh gestures share one request per visible panel',()async{
    final refresh=WorkspaceRefresh(),gate=Completer<void>();
    var calls=0;
    Future<void> listener()async{calls++;await gate.future;}
    refresh.add(listener);
    final first=refresh.run(),second=refresh.run();
    expect(calls,1);
    gate.complete();
    await Future.wait([first,second]);
    await refresh.run();
    expect(calls,2);
    refresh.remove(listener);
    await refresh.run();
    expect(calls,2);
  });
  test('stale data cannot be retained on revoked access',(){
    expect(workspaceAccessDenied(const QrApiException('ACCOUNT_CHANGED')),isTrue);
    expect(workspaceAccessDenied(const QrApiException('MEMBERSHIP_REQUIRED',status:403)),isTrue);
    expect(workspaceAccessDenied(const QrApiException('REQUEST_FAILED',status:503)),isFalse);
  });
  test('QIRI history is restricted to one account, school and role',(){
    final history=AcademicConversation('synthetic','a','student');
    AcademicAssistantService service(String uid,String school,String role)=>AcademicAssistantService(uid:uid,schoolId:school,role:role);
    expect(history.matches(service('synthetic','a','student')),isTrue);
    expect(history.matches(service('other','a','student')),isFalse);
    expect(history.matches(service('synthetic','b','student')),isFalse);
    expect(history.matches(service('synthetic','a','lecturer')),isFalse);
  });
  testWidgets('QIRI shortcut can be opened and dragged to hide', (tester)async{
    var opens=0,hides=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:QiriBubble(
      initialPosition:const Offset(1,.22),open:()=>opens++,hide:()=>hides++,child:const SizedBox.expand()))));
    final bubble=find.byKey(const Key('qiri-bubble'));
    await tester.tap(bubble);await tester.pump();
    expect(opens,1);
    await tester.drag(bubble,const Offset(-370,470));await tester.pump();
    expect(hides,1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
