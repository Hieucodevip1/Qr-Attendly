import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';

void main() {
  testWidgets('personal sign-in has no legacy ID button and keeps the submit action',
      (tester) async {
    await tester.pumpWidget(GetMaterialApp(home: AccountSignIn(
      emailSignIn: (email, password) async => throw StateError('Not used'),
      cleanupFailedSignIn: () async {},
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('legacy-account-sign-in')), findsNothing);
    expect(find.byKey(const Key('school-sign-in-submit')), findsNothing);
    if (AccountV2.strict) expect(AccountV2.enabled, isTrue);
    expect(find.byKey(const Key('account-sign-in-submit')), findsOneWidget);
    expect(find.byKey(const Key('personal-to-register')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
