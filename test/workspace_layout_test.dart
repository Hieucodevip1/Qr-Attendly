import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';

void main(){
  test('responsive policy honors narrow screens and large text',(){
    expect(WorkspaceLayout.wideNavigation(320,1),isFalse);
    expect(WorkspaceLayout.wideNavigation(1200,1),isTrue);
    expect(WorkspaceLayout.wideNavigation(1200,2),isFalse);
    expect(WorkspaceLayout.columns(700,1),2);
    expect(WorkspaceLayout.columns(700,2),1);
    expect(WorkspaceLayout.columnWidth(700,2),344);
    expect(WorkspaceLayout.compact(320,700),isTrue);
    expect(WorkspaceLayout.compact(390,844),isFalse);
    expect(WorkspaceLayout.compact(1280,800),isFalse);
    expect(WorkspaceLayout.weekDayColumns(326,1),7);
    expect(WorkspaceLayout.weekDayColumns(325,1),4);
    expect(WorkspaceLayout.weekDayColumns(350,1.6),4);
  });
  for(final scale in [1.0,1.15,1.8]){
    testWidgets('V2 next lesson actions fit and remain actionable at text scale $scale',(tester)async{
      tester.view.physicalSize=const Size(320,700);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var attendance=0,timetable=0;
      await tester.pumpWidget(MaterialApp(theme:lightmode,
        builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
          textScaler:TextScaler.linear(scale)),child:child!),
        home:Scaffold(body:WorkspaceDetailList(children:[
          WorkspaceNextLessonCard(heading:'Buổi học tiếp theo',title:'Lập trình Game nâng cao',
            time:'14:00 – 15:40',room:'A7.309',attendanceLabel:'Quét QR',
            scheduleLabel:'Xem lịch',attendanceIcon:Icons.qr_code_scanner_rounded,
            onAttendance:()=>attendance++,onSchedule:()=>timetable++),
        ]))));
      await tester.pumpAndSettle();
      final action=find.byKey(const Key('home-primary-attendance'));
      final schedule=find.byKey(const Key('home-view-schedule'));
      expect(tester.getSize(action).height,greaterThanOrEqualTo(48));
      expect(tester.getSize(schedule).height,greaterThanOrEqualTo(48));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.ensureVisible(schedule);
      await tester.tap(schedule);
      expect(attendance,1);expect(timetable,1);
      expect(tester.takeException(),isNull);
    });
  }
  for(final size in [const Size(320,640),const Size(1280,800)]){
    for(final theme in [lightmode,darkmode]){
      testWidgets('workspace cards fit ${size.width} ${theme.brightness}',(tester)async{
        tester.view.physicalSize=size;
        tester.view.devicePixelRatio=1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(theme:theme,home:AuthShell(workspace:true,child:
          WorkspaceActionGrid(children:[
            OutlinedButton(key:const Key('a'),onPressed:(){},child:const Text('Quản lý thông báo trường và lớp học phần')),
            OutlinedButton(key:const Key('b'),onPressed:(){},child:const Text('Attendance analytics and records')),
          ]))));
        await tester.pumpAndSettle();
        final first=tester.getRect(find.byKey(const Key('a'))),second=tester.getRect(find.byKey(const Key('b')));
        if(size.width>=960){expect(first.top,second.top);expect(first.right,lessThan(second.left));}
        else{expect(first.bottom,lessThan(second.top));}
        expect(tester.takeException(),isNull);
      });
    }
  }
}
