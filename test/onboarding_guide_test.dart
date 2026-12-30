import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';

Widget app(Widget child) => GetMaterialApp(
  locale: const Locale('vi', 'VN'), translations: AppTranslations(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('only completion of the current guide version suppresses first run', () {
    expect(needsOnboarding(null), isTrue);
    expect(needsOnboarding(0), isTrue);
    expect(needsOnboarding('1'), isTrue);
    expect(needsOnboarding(onboardingGuideVersion), isFalse);
  });

  testWidgets('guide acts only on explicit choices and can be skipped', (tester) async {
    final selected = <OnboardingChoice>[];
    await tester.pumpWidget(app(OnboardingGuide(
      schoolSignInAvailable: true, onChoice: selected.add)));
    expect(selected, isEmpty);
    for (final choice in OnboardingChoice.values) {
      final button = find.byKey(ValueKey('onboarding-${choice.name}'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(selected, OnboardingChoice.values);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unconfigured school authentication is not offered', (tester) async {
    await tester.pumpWidget(app(OnboardingGuide(
      schoolSignInAvailable: false, onChoice: (_) {})));
    expect(find.byKey(const Key('onboarding-school')), findsNothing);
    expect(find.byKey(const Key('onboarding-personal')), findsOneWidget);
    expect(find.byKey(const Key('onboarding-register')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('signed-in help never navigates to sign-in or starts permissions', (tester) async {
    await tester.pumpWidget(app(const OnboardingGuide(schoolSignInAvailable: true)));
    for (final choice in OnboardingChoice.values) {
      expect(find.byKey(ValueKey('onboarding-${choice.name}')), findsNothing);
    }
    expect(find.text('Quyền camera'), findsOneWidget);
    expect(find.text('Quyền thông báo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('welcome skips, saves completion and offers a way to reopen the guide', (tester) async {
    Object? version;
    Widget start() => GetMaterialApp(
      locale: const Locale('vi','VN'), translations: AppTranslations(),
      home: WelcomePage(
        readGuideVersion: () => version,
        markGuideComplete: () async { version = onboardingGuideVersion; },
      ),
    );
    await tester.pumpWidget(start());
    final skip = find.byKey(const Key('onboarding-skip'));
    final reopen = find.byKey(const Key('onboarding-reopen'));
    expect(skip, findsOneWidget);
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(version, onboardingGuideVersion);
    expect(skip, findsNothing);
    await tester.ensureVisible(reopen);
    await tester.tap(reopen);
    await tester.pumpAndSettle();
    expect(skip, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
    await tester.pumpWidget(start());
    expect(skip, findsNothing);
    expect(reopen, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });

  testWidgets('first-launch personal account directly reaches sign-in on a small screen', (tester) async {
    tester.view.physicalSize = const Size(320,640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Object? version;
    await tester.pumpWidget(GetMaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      locale: const Locale('vi','VN'), translations: AppTranslations(),
      initialRoute: '/',
      getPages: [
        GetPage(name: '/',page:()=>WelcomePage(
          readGuideVersion:()=>version,
          markGuideComplete:()async{version=onboardingGuideVersion;},
        )),
        GetPage(name:'/AccountSignIn',page:()=>const Scaffold(body:Text('Sign-in destination'))),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds:2));
    await tester.pumpAndSettle();
    final choice=find.byKey(const Key('onboarding-personal'));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(find.text('Sign-in destination'),findsOneWidget);
    expect(version,onboardingGuideVersion);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
