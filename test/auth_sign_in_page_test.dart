import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('school sign-in fits a narrow screen and requires a school in $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(brightness: brightness),
        home: SchoolAccountSignIn(loadSchools: () async => const [
          SchoolInfo(id: 'demo-a', code: 'DEMO-A', name: 'Demo A', countryCode: 'VN'),
        ]),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('schoolLoginTitle'), findsOneWidget);
      expect(find.text('schoolLoginSubtitle'), findsOneWidget);
      expect(find.byKey(const Key('school-sign-in-submit')), findsOneWidget);
      // No school selected yet: the form validates instead of calling Firebase.
      final submit = find.byKey(const Key('school-sign-in-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('pleaseSelectSchool'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
    });
  }
}
