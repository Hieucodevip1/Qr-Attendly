import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';

ApiSchedule sampleSchedule(String role) => ApiSchedule(
  schoolId: 'demo-a', role: role, source: 'demo',
  timeZone: 'Asia/Ho_Chi_Minh', weekStart: '2026-12-21', weekEnd: '2026-12-28',
  sessions: [
    ApiScheduleSession(id:'monday',title:'Testing course',room:'B101',courseCode:'IT101',
      startAt:DateTime.utc(2026,12,21,2),endAt:DateTime.utc(2026,12,21,4),
      lecturerName:'Demo Lecturer',sectionCode:'DEMO-IT101-01',academicYear:'2026-2027',
      semester:'HK1',academicWeek:18,periodStart:1,periodEnd:2,credits:3),
    ApiScheduleSession(id:'tuesday',title:'Database course',room:'B102',
      startAt:DateTime.utc(2026,12,22,2),endAt:DateTime.utc(2026,12,22,4)),
  ],
);

Widget screen(String role,{required ValueChanged<int> change, Locale locale=const Locale('vi','VN')}) =>
    GetMaterialApp(translations:AppTranslations(),locale:locale,
      fallbackLocale:const Locale('en','US'),
      supportedLocales:const [Locale('vi','VN'),Locale('en','US')],
      localizationsDelegates:GlobalMaterialLocalizations.delegates,
      theme:ThemeData(brightness:role=='lecturer'?Brightness.dark:Brightness.light),
      builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
        textScaler:const TextScaler.linear(1.15)),child:child!),
      home:Scaffold(body:ListView(padding:const EdgeInsets.all(16),children:[
        SchoolWeekSchedule(schedule:sampleSchedule(role),schoolName:'Demo School',
          weekOffset:0,onWeekChanged:change,onRefresh:(){},now:DateTime.utc(2026,12,21,3)),
      ])));

void main(){
  for(final role in ['student','lecturer']){
    testWidgets('V2 calendar day modes have contrasting labels and seven targets on 390dp: $role',(tester)async{
      tester.view.physicalSize=const Size(390,844);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(screen(role,change:(_){}));
      await tester.pumpAndSettle();
      final palette=V2Design.colors(role=='lecturer'?Brightness.dark:Brightness.light);
      for(final key in ['tt-view-day','tt-toggle-grid','tt-view-month']){
        final button=tester.widget<TextButton>(find.byKey(Key(key)));
        final bg=(button.style!.backgroundColor!.resolve({})==Colors.transparent
          ? palette.surface:button.style!.backgroundColor!.resolve({})!).computeLuminance();
        final fg=button.style!.foregroundColor!.resolve({})!.computeLuminance();
        final ratio=bg>fg?(bg+.05)/(fg+.05):(fg+.05)/(bg+.05);
        expect(ratio,greaterThanOrEqualTo(4.5));
      }
      final monday=tester.getRect(find.byKey(const Key('tt-day-1')));
      final sunday=tester.getRect(find.byKey(const Key('tt-day-7')));
      expect(monday.top,sunday.top);
      expect(monday.width,greaterThanOrEqualTo(44));
      expect(monday.height,greaterThanOrEqualTo(48));
      expect(sunday.right,lessThanOrEqualTo(390));
      await tester.tap(find.byKey(const Key('tt-toggle-grid')));
      await tester.pumpAndSettle();
      final week=tester.widget<TextButton>(find.byKey(const Key('tt-toggle-grid')));
      expect(week.style!.backgroundColor!.resolve({}),palette.accentSoft);
      expect(week.style!.foregroundColor!.resolve({}),palette.accent);
      expect(tester.takeException(),isNull);
    });
  }
  for(final role in ['student','lecturer']){
    testWidgets('week agenda and session details fit a narrow phone: $role',(tester) async {
      tester.view.physicalSize=const Size(320,720);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? target;
      await tester.pumpWidget(screen(role,change:(n)=>target=n));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      expect(find.text('Testing course'),findsOneWidget);
      expect(find.text('Database course'),findsNothing);
      await tester.tap(find.byKey(const Key('tt-day-2')));
      await tester.pumpAndSettle();
      expect(find.text('Database course'),findsOneWidget);
      expect(find.text('Testing course'),findsNothing);
      await tester.tap(find.byKey(const Key('tt-day-1')));
      await tester.pumpAndSettle();
      final tile=find.byKey(const Key('tt-session-monday'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(SchoolSessionDetail),findsOneWidget);
      expect(find.text('Testing course'),findsOneWidget);
      expect(find.text('Demo School'),findsOneWidget);
      final section=find.text('DEMO-IT101-01');
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      expect(section,findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.tap(find.byKey(const Key('tt-detail-back')));
      await tester.pumpAndSettle();
      final next=find.byKey(const Key('tt-next-week'));
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next.hitTestable());
      expect(target,1);
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('desktop weekly grid switches to all seven days',(tester) async {
    tester.view.physicalSize=const Size(960,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(screen('student',change:(_){},locale:const Locale('en','US')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tt-toggle-grid')));
    await tester.pumpAndSettle();
    expect(find.text('Testing course'),findsOneWidget);
    expect(find.text('Database course'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('V2 calendar week and month modes on mobile retain real sessions', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(screen('student', change: (_) {}, locale: const Locale('en','US')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tt-toggle-grid')));
    await tester.pumpAndSettle();
    expect(find.text('Testing course'), findsOneWidget);
    expect(find.text('Database course'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tt-view-month')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('tt-view-day')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);
    expect(find.text('Testing course'), findsOneWidget);
    expect(find.text('Database course'), findsNothing);
  });

  testWidgets('V2 home next lesson is selected from the authorized timetable', (tester) async {
    ApiScheduleSession? next;
    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(), locale: const Locale('en','US'),
      home: Scaffold(body: ListView(children: [
        SchoolWeekSchedule(schedule: sampleSchedule('student'), todayOnly: true,
          now: DateTime.utc(2026,12,21,1), weekOffset: 0,
          onWeekChanged: (_) {}, onRefresh: () {},
          homeHeaderBuilder: (row, start, end, available) {
            next = row;
            return Text('Preview: ${row?.title ?? ''}');
          }),
      ])),
    ));
    await tester.pumpAndSettle();
    expect(next?.id, 'monday');
    expect(find.text('Preview: Testing course'), findsOneWidget);
  });

  testWidgets('lecturer action appears on lesson card without narrow-screen overflow',(tester) async {
    tester.view.physicalSize=const Size(320,720);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now=DateTime.utc(2026,12,21,3);
    final row=ApiScheduleSession(id:'direct',title:'Test course',room:'A101',
      startAt:now.subtract(const Duration(hours:1)),endAt:now.add(const Duration(hours:1)),
      attendance:AttendanceAvailability(opensAt:now.subtract(const Duration(hours:1)),
        scheduledEndAt:now.add(const Duration(hours:1)),extensionUntil:now.add(const Duration(minutes:90))));
    final schedule=ApiSchedule(schoolId:'demo-a',role:'lecturer',source:'demo',
      sessions:[row],serverNow:now,timeZone:'Asia/Ho_Chi_Minh',
      weekStart:'2026-12-21',weekEnd:'2026-12-28');
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('vi','VN'),
      home:Scaffold(body:ListView(children:[
        SchoolWeekSchedule(schedule:schedule,accountUid:'test-teacher',weekOffset:0,
          onWeekChanged:(_){},onRefresh:(){},now:now),
      ]))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tt-attendance-direct')),findsOneWidget);
    expect(find.byKey(const Key('tt-session-direct')),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  for (final width in [320.0, 1024.0]) {
    testWidgets('lecturer detail has one visible header action at width $width',(tester) async {
      tester.view.physicalSize=Size(width,720);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final start=DateTime.utc(2026,12,21,2);
      final end=start.add(const Duration(hours:2));
      final row=ApiScheduleSession(id:'direct',title:'Database systems and software engineering',
        room:'A101',startAt:start,endAt:end,
        attendance:AttendanceAvailability(opensAt:start.subtract(const Duration(minutes:15)),
          scheduledEndAt:end,extensionUntil:end.add(const Duration(minutes:30))));
      Future<void> show(DateTime now) async {
        await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
          home:SchoolSessionDetail(key:ValueKey(now),session:row,schoolName:'Demo School',
            role:'lecturer',timeLabel:'UTC',start:start,end:end,schoolId:'demo-a',
            accountUid:'test-teacher',serverNow:now,now:now)));
        await tester.pumpAndSettle();
      }
      final action=find.byKey(const Key('att-from-lesson'));
      await show(start.subtract(const Duration(minutes:16)));
      expect(action,findsOneWidget);
      expect(tester.widget<FilledButton>(action).onPressed,isNull);
      await show(start);
      expect(action,findsOneWidget);
      expect(tester.widget<FilledButton>(action).onPressed,isNotNull);
      expect(find.text('Open attendance'),findsOneWidget);
      expect(action.hitTestable(),findsOneWidget);
      expect(tester.getBottomLeft(action).dy,lessThan(tester.getTopLeft(find.text('UTC')).dy));
      await show(end.add(const Duration(minutes:1)));
      expect(find.text('Supplemental attendance'),findsOneWidget);
      expect(tester.widget<FilledButton>(action).onPressed,isNotNull);
      await show(end.add(const Duration(minutes:30)));
      expect(tester.widget<FilledButton>(action).onPressed,isNull);
      expect(tester.takeException(),isNull);
    });
  }
  for(final width in [320.0,1024.0]){
    testWidgets('student scan is in header and status is visible on schedule at width $width',(tester)async{
      tester.view.physicalSize=Size(width,720);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now=DateTime.utc(2026,12,21,3);
      final row=ApiScheduleSession(id:'direct-student',title:'Database systems',room:'A101',
        startAt:now.subtract(const Duration(minutes:5)),endAt:now.add(const Duration(hours:1)),
        studentAttendance:StudentLessonAttendance(status:'pending',hasRounds:true,leaveStatus:'pending',
          activeUntil:now.add(const Duration(minutes:5))));
      final schedule=ApiSchedule(schoolId:'demo-a',role:'student',source:'demo',sessions:[row],
        serverNow:now,timeZone:'Asia/Ho_Chi_Minh',weekStart:'2026-12-21',weekEnd:'2026-12-28');
      await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('vi','VN'),
        theme:ThemeData(brightness:width==320?Brightness.light:Brightness.dark),
        home:Scaffold(body:ListView(padding:const EdgeInsets.all(16),children:[
          SchoolWeekSchedule(schedule:schedule,schoolName:'Demo School',accountUid:'test-student',
            todayOnly:true,weekOffset:0,onWeekChanged:(_){},onRefresh:(){},now:now),
        ]))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tt-student-status-direct-student')),findsOneWidget);
      expect(find.text('Đang mở điểm danh'),findsOneWidget);
      expect(find.text('Đơn nghỉ: Chờ xét duyệt'),findsOneWidget);
      await tester.tap(find.byKey(const Key('tt-session-direct-student')));
      await tester.pumpAndSettle();
      final action=find.byKey(const Key('att-from-lesson'));
      expect(action,findsOneWidget);
      expect(action.hitTestable(),findsOneWidget);
      expect(find.byKey(const Key('tt-detail-student-status')),findsOneWidget);
      expect(find.text('Đang mở điểm danh'),findsOneWidget);
      expect(tester.getBottomLeft(action).dy,lessThan(tester.getTopLeft(find.text('${'ttSchoolTime'.tr}: Asia/Ho_Chi_Minh')).dy));
      expect(tester.takeException(),isNull);
    });
  }

}
