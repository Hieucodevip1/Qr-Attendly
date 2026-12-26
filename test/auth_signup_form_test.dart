import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

void main() {
  testWidgets('signup supports narrow screens and checks password confirmation', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final name = TextEditingController(text: 'Test Student');
    final email = TextEditingController(text: 'student@example.test');
    final password = TextEditingController(text: 'abcdef');
    final confirm = TextEditingController(text: 'different');
    final formKey = GlobalKey<FormState>();
    addTearDown(() {
      name.dispose(); email.dispose(); password.dispose(); confirm.dispose();
    });
    await tester.pumpWidget(GetMaterialApp(home: AuthSignupForm(
      lecturer: false, formKey: formKey,
      schools: const [SchoolInfo(id: 'demo-a', code: 'DEMO-A', name: 'Demo A')],
      schoolId: 'demo-a', onSchoolChanged: (_) {}, academicFields: const [],
      name: name, email: email, password: password, confirmation: confirm,
      obscure: true, obscureConfirmation: true, busy: false,
      togglePassword: () {}, toggleConfirmation: () {}, submit: () {},
    )));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(formKey.currentState!.validate(), isFalse);
    confirm.text = 'abcdef';
    await tester.pump();
    expect(formKey.currentState!.validate(), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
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
