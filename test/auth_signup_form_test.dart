import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';

void main() {
  testWidgets('shared auth field supports narrow screens, required checks and password visibility', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final formKey = GlobalKey<FormState>();
    final password = TextEditingController();
    addTearDown(password.dispose);
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(
      body: SingleChildScrollView(
        child: Form(
          key: formKey,
          child: AuthPasswordField(controller: password, label: 'Password'),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(formKey.currentState!.validate(), isFalse);
    password.text = 'abcdef';
    await tester.pump();
    expect(formKey.currentState!.validate(), isTrue);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).obscureText, true);
    await tester.tap(find.byTooltip('authShowPassword'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, false);
    await tester.tap(find.byTooltip('authHidePassword'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, true);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });

  testWidgets('app messenger displays feedback without a GetX overlay', (tester) async {
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: appMessengerKey,
      home: const Scaffold(body: Text('Screen')),
    ));
    showAlert('Success', 'Saved', Colors.green);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
