import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';

void main() {
  testWidgets('independent signup has no school or role selection and validates passwords', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(GetMaterialApp(home: const AccountSignUp()));
    await tester.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    expect(inputs, findsNWidgets(3));
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.enterText(inputs.at(0), 'student@example.test');
    await tester.enterText(inputs.at(1), 'abcdef');
    await tester.ensureVisible(inputs.at(2));
    await tester.enterText(inputs.at(2), 'wrong');
    final button = find.byType(FilledButton);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('authPasswordMismatch'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
