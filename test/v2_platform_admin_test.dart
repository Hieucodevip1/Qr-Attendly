import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/PlatformOperations.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/OperationsStatusPage.dart';
import 'package:qr_attendly/views/shared/PlatformAdminPages.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';

Map<String,dynamic> worker(String status)=>{'id':'school-api-sync','status':status,'scheduled':true,
  'failed':0,'truncated':false};
Widget harness(Widget child,{bool dark=false})=>GetMaterialApp(
  translations:AppTranslations(),locale:const Locale('en','US'),
  theme:ThemeData(brightness:dark?Brightness.dark:Brightness.light),
  builder:(context,content)=>MediaQuery(data:MediaQuery.of(context).copyWith(
    textScaler:const TextScaler.linear(1.8)),child:content!),
  home:Scaffold(body:ListView(padding:const EdgeInsets.all(12),children:[child])),
);
void main(){
  test('unknown operations remain distinct from zeros and actual response',(){
    final snap=PlatformOperations.fromJson({'checkedAt':'2027-01-05T01:00:00Z',
      'requestPath':'reachable','items':[worker('unknown')],
      'deletionQueue':{'count':50,'truncated':true},'connectorErrors':null},responseMs:24);
    expect(snap.healthy,0);
    expect(snap.unknown,6);
    expect(snap.deletionQueue?.label,'50+');
    expect(operationMetrics(snap).map((m)=>m.value),['24 ms','0','50+','—']);
    expect(()=>PlatformWorker.fromJson(worker('invented')),throwsFormatException);
    expect(platformOverviewMetrics(null,null).map((m)=>m.value),['—','—','—','—']);
  });
  for(final dark in [false,true]){
    testWidgets('school card shows unknown integration instead of fake success (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,700);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final school=PlatformSchoolSummary.fromJson({'id':'test-school','name':'Synthetic University',
        'countryCode':'VN','status':'active','configured':null,'syncStatus':'unknown','stale':false,'circuitOpen':false});
      await tester.pumpWidget(harness(PlatformSchoolCard(school:school,onTap:(){}),dark:dark));
      await tester.pumpAndSettle();
      expect(find.text('No sync status'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
    testWidgets('unknown worker card legible (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,700);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(harness(OperationsWorkerCard(worker:PlatformWorker.fromJson(worker('unknown'))),dark:dark));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('admin metric grid shows unavailable values',(tester)async{
    await tester.pumpWidget(harness(WorkspaceMetricGrid(metrics:platformOverviewMetrics(null,null))));
    await tester.pumpAndSettle();
    expect(find.text('—'),findsNWidgets(4));expect(find.text('0'),findsNothing);
  });
}
