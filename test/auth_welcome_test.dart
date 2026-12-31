import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/views/shared/AccountTypePage.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/QiriFace.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
    await GetStorage.init();
  });
  setUp(() async => await GetStorage().erase());

  for (final brightness in Brightness.values) {
    testWidgets('welcome greets with QIRI, marks onboarding done and continues to account type in $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      expect(needsOnboarding(GetStorage().read(onboardingGuideKey)), isTrue);
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(brightness: brightness),
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => const WelcomePage()),
          GetPage(name: '/AccountType', page: () => const AccountTypePage()),
        ],
      ));
      await tester.pumpAndSettle();
      expect(find.byType(QiriFace), findsOneWidget);
      expect(find.text('authWelcomeTitle'), findsOneWidget);
      final continueButton = find.byKey(const Key('welcome-continue'));
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(GetStorage().read(onboardingGuideKey), onboardingGuideVersion);
      expect(needsOnboarding(GetStorage().read(onboardingGuideKey)), isFalse);
      expect(find.byType(AccountTypePage), findsOneWidget);
      expect(find.byKey(const Key('account-type-school')), findsOneWidget);
      expect(find.byKey(const Key('account-type-personal')), findsOneWidget);
      expect(find.byKey(const Key('account-type-register')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
    });
  }
}
