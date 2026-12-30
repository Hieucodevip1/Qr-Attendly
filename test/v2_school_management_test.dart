import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolAttendanceMonitorPage.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';

Map<String,dynamic> lesson(String id,String status)=>{'lessonId':id,'title':'Synthetic course title',
  'courseCode':'CS101','sectionCode':'01','room':'R1','startTime':'07:00','endTime':'08:40',
  'status':status,'studentCount':42};

Widget harness(Widget child,{bool dark=false})=>GetMaterialApp(
  translations:AppTranslations(),locale:const Locale('en','US'),
  theme:ThemeData(brightness:dark?Brightness.dark:Brightness.light),
  builder:(context,content)=>MediaQuery(data:MediaQuery.of(context).copyWith(
    textScaler:const TextScaler.linear(1.8)),child:content!),
  home:Scaffold(body:ListView(padding:const EdgeInsets.all(12),children:[child])),
);

void main(){
  test('school day only accepts known states and bounded counts',(){
    final rows=SchoolDayLesson.statuses.map((status)=>SchoolDayLesson.fromJson(lesson(status,status))).toList();
    expect(schoolDayMetrics(rows,loaded:true).map((m)=>m.value),['1','1','1','1']);
    expect(schoolDayMetrics([],loaded:false).map((m)=>m.value),['—','—','—','—']);
    expect(()=>SchoolDayLesson.fromJson(lesson('a','wrong')),throwsFormatException);
    expect(()=>SchoolDayLesson.fromJson({...lesson('a','open'),'studentCount':121}),throwsFormatException);
  });
  for(final dark in [false,true]){
    testWidgets('school attendance card is readable and explicitly loads counts (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,700);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final item=SchoolDayLesson.fromJson(lesson('lesson-a','open'));
      var calls=0;
      await tester.pumpWidget(harness(SchoolDayLessonCard(lesson:item,onLoad:()=>calls++),dark:dark));
      await tester.pumpAndSettle();
      expect(find.text('— / 42'),findsOneWidget);
      expect(find.text('Open'),findsOneWidget);
      final load=find.byKey(const ValueKey('v2-school-count-lesson-a'));
      await Scrollable.ensureVisible(tester.element(load),alignment:.5);
      await tester.pumpAndSettle();
      await tester.tap(load.hitTestable());
      expect(calls,1);
      await tester.pumpWidget(harness(SchoolDayLessonCard(lesson:item,confirmed:35),dark:dark));
      await tester.pumpAndSettle();
      expect(find.text('35 / 42'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('cancelled lesson cannot load session counts',(tester)async{
    final item=SchoolDayLesson.fromJson(lesson('cancelled','cancelled'));
    await tester.pumpWidget(harness(SchoolDayLessonCard(lesson:item,onLoad:(){})));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'),findsOneWidget);
    expect(find.byKey(const ValueKey('v2-school-count-cancelled')),findsNothing);
  });
  testWidgets('metric grid hides unavailable numbers',(tester)async{
    await tester.pumpWidget(harness(WorkspaceMetricGrid(metrics:schoolDayMetrics([],loaded:false))));
    await tester.pumpAndSettle();
    expect(find.text('—'),findsNWidgets(4));expect(find.text('0'),findsNothing);
  });
}
