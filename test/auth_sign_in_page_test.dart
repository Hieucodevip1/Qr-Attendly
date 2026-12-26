import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthSignInPage.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('sign-in fits a narrow screen and action works in $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final account = TextEditingController();
      final password = TextEditingController();
      addTearDown(account.dispose);
      addTearDown(password.dispose);
      var signIns = 0;
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(brightness: brightness),
        home: AuthSignInPage(
          lecturer: false,
          schools: const [SchoolInfo(id: 'a', code: 'A', name: 'School A')],
          selectedSchoolId: 'a',
          onSchoolChanged: (_) {},
          accountController: account,
          passwordController: password,
          obscure: true,
          onTogglePassword: () {},
          onSignIn: () { signIns++; },
          onForgotPassword: () {},
          onSignUp: () {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsNWidgets(2));
      final submit = find.byType(FilledButton);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      expect(signIns, 1);
      // Dispose the mounted form before its controllers are disposed.
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
