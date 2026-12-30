import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';

void main(){
  test('attendance metrics distinguish verified zero, unavailable and partial',(){
    const counts={'present':18,'late':2,'absent':0,'excused':1};
    expect(attendanceMetrics(counts,complete:true).map((m)=>m.value),['18','2','0','1']);
    expect(attendanceMetrics(counts,complete:false).map((m)=>m.value),List.filled(4,'—'));
    expect(attendanceMetrics({'present':0},complete:true).map((m)=>m.value),['0','—','—','—']);
  });
  for(final dark in [false,true]){
    testWidgets('V2 metrics and menu support narrow screen with large text (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,640);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var taps=0;
      await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
        theme:ThemeData(brightness:dark?Brightness.dark:Brightness.light),
        builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
          textScaler:const TextScaler.linear(1.8)),child:child!),
        home:Scaffold(body:ListView(padding:const EdgeInsets.all(12),children:[
          WorkspaceMetricGrid(metrics:attendanceMetrics(const {'present':18,'late':2,'absent':0,'excused':1},complete:true)),
          WorkspaceMenuGroup(title:'Account',children:[
            WorkspaceMenuRow(key:const Key('security'),icon:Icons.shield_outlined,
              title:'Security and recovery',onTap:()=>taps++),
          ]),
        ]))));
      await tester.pumpAndSettle();
      expect(find.text('18'),findsOneWidget);
      final security=find.byKey(const Key('security'));
      await tester.scrollUntilVisible(security,100);
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(security),alignment:0.5);
      await tester.pumpAndSettle();
      expect(security.hitTestable(),findsOneWidget);
      await tester.tap(security.hitTestable());
      await tester.pumpAndSettle();
      expect(taps,1);
      expect(tester.takeException(),isNull);
    });
  }
}
