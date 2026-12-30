import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

void main() {
  for (final role in ['student', 'lecturer']) {
    for (final size in [const Size(360, 780), const Size(1200, 800)]) {
      testWidgets('$role opens its existing attendance and schedule views at ${size.width}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final member = SchoolMembership.tryFromMap(
          SchoolMembershipRequest.requestId('ui-fixture', role),
          {'schoolId': 'ui-fixture', 'role': role, 'status': 'active'},
        )!;
        await tester.pumpWidget(GetMaterialApp(
          translations: AppTranslations(), locale: const Locale('en'),
          theme: lightmode,
          home: SchoolDashboard(membership: member, schoolName: 'Synthetic University',
            displayName: 'Fixture Account', onSwitchSchool: () {}),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('qr-attendly-logo-02')), findsWidgets);
        await tester.tap(find.byKey(const Key('open-utilities')));
        await tester.pumpAndSettle();
        expect(find.text('Utilities'), findsOneWidget);
        expect(find.byType(WorkspaceShortcutGroup), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final primary = find.byKey(const Key('home-primary-attendance'));
        expect(primary, findsOneWidget);
        expect(tester.widget<WorkspaceActionCard>(primary).title,
          role == 'lecturer' ? 'Manage attendance' : 'Scan attendance QR');
        await tester.tap(primary);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('dashboard-page-qr')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('nav-schedule')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('dashboard-page-schedule')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for(final role in ['student','lecturer']){
    testWidgets('$role compact home respects safe insets and retains navigation at 115% text',(tester)async{
      tester.view.physicalSize=const Size(320,700);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final member=SchoolMembership.tryFromMap(
        SchoolMembershipRequest.requestId('ui-fixture',role),
        {'schoolId':'ui-fixture','role':role,'status':'active'})!;
      await tester.pumpWidget(GetMaterialApp(
        translations:AppTranslations(),locale:const Locale('vi','VN'),theme:lightmode,
        builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
          textScaler:const TextScaler.linear(1.15),
          padding:const EdgeInsets.only(top:24,bottom:24),
          viewPadding:const EdgeInsets.only(top:24,bottom:24)),child:child!),
        home:SchoolDashboard(membership:member,schoolName:'Trường đại học kiểm thử (Demo)',
          displayName:role=='student'?'Sinh viên Demo':'Giảng viên Demo',onSwitchSchool:(){}),
      ));
      await tester.pumpAndSettle();
      final primary=find.byKey(const Key('home-primary-attendance'));
      final nav=find.byKey(const ValueKey('nav-home'));
      expect(primary.hitTestable(),findsOneWidget);
      expect(tester.getSize(nav).height,lessThanOrEqualTo(85));
      expect(tester.getRect(primary).bottom,lessThan(tester.getRect(nav).top));
      for(final page in ['schedule','qr','attendance','account','home']){
        final target=find.byKey(ValueKey('nav-$page'));
        expect(target.hitTestable(),findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('dashboard-page-$page')),findsOneWidget);
        expect(tester.takeException(),isNull);
      }
    });
  }
  for (final isPlatform in [false, true]) {
    for (final theme in [lightmode, darkmode]) {
      testWidgets('${isPlatform ? 'platform' : 'school'} management cards wrap with large text ${theme.brightness}', (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var taps = 0;
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(body: WorkspaceDetailList(children: [
            WorkspaceScopeHeader(icon: isPlatform ? Icons.admin_panel_settings : Icons.school,
              title: isPlatform ? 'Quản trị hệ thống' : 'Trường đại học kiểm thử',
              scope: isPlatform ? 'Phạm vi toàn hệ thống' : 'Phạm vi một trường'),
            WorkspaceActionSection(title: isPlatform ? 'Vận hành hệ thống' : 'Quản lý thành viên', children: [
              WorkspaceActionCard(key: const Key('role-first'), icon: Icons.monitor_heart_outlined,
                title: isPlatform ? 'Tình trạng dịch vụ' : 'Danh sách sinh viên, giảng viên',
                description: 'Dữ liệu kiểm thử theo phạm vi được cấp.', onTap: () => taps++),
              const WorkspaceActionCard(icon: Icons.sync, title: 'Đồng bộ dữ liệu', onTap: null),
            ]),
          ])),
        ));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('role-first')));
        await tester.tap(find.byKey(const Key('role-first')));
        await tester.pumpAndSettle();
        expect(taps, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
