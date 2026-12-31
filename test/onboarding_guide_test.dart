import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';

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

}
