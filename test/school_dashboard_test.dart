import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';

void main() {
  for (final role in ['student', 'lecturer']) {
    testWidgets('dashboard $role fits phone and switches workspace', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var switches = 0;
      final grant = SchoolMembership.tryFromMap('${role}__demo-b', {
        'schoolId': 'demo-b', 'role': role, 'status': 'active',
      })!;
      await tester.pumpWidget(GetMaterialApp(home: SchoolDashboard(
        membership: grant, schoolName: 'International Demo School',
        onSwitchSchool: () => switches++,
      )));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('International Demo School'), findsOneWidget);
      await tester.tap(find.byKey(const Key('switch-school')));
      expect(switches, 1);
      final label = role == 'student' ? 'dashboardScan'.tr : 'dashboardOpenAttendance'.tr;
      await tester.scrollUntilVisible(find.text(label), 160);
      expect(find.text(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
