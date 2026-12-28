import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('welcome and common sign-in share a brand and fit $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(brightness: brightness),
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => WelcomePage(
            readGuideVersion: () => onboardingGuideVersion)),
          GetPage(name: '/AccountSignIn', page: () => const AccountSignIn()),
        ],
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AuthBrandMark), findsOneWidget);
      final signIn = find.byType(FilledButton);
      await tester.ensureVisible(signIn);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.byType(AccountSignIn), findsOneWidget);
      expect(find.text('authLegacySignIn'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
    });
  }
}
