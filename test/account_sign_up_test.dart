import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';

void main() {
  testWidgets('personal signup asks for name, email and matching passwords without school or role selection', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(GetMaterialApp(home: const AccountSignUp()));
    await tester.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    expect(inputs, findsNWidgets(4));
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.enterText(inputs.at(0), 'Nguyen Minh Anh');
    await tester.enterText(inputs.at(1), 'student@example.test');
    await tester.enterText(inputs.at(2), 'abcdef');
    await tester.ensureVisible(inputs.at(3));
    await tester.enterText(inputs.at(3), 'wrong');
    final button = find.byKey(const Key('account-sign-up-submit'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('authPasswordMismatch'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
