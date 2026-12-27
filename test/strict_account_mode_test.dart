import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';

void main() {
  testWidgets('strict Account V2 cannot navigate through the legacy ID login button',
      (tester) async {
    await tester.pumpWidget(GetMaterialApp(home: AccountSignIn(
      emailSignIn: (email, password) async => throw StateError('Not used'),
      cleanupFailedSignIn: () async {},
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('legacy-account-sign-in')),
      AccountV2.strict ? findsNothing : findsOneWidget);
    if (AccountV2.strict) expect(AccountV2.enabled, isTrue);
    expect(find.byKey(const Key('account-sign-in-submit')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
