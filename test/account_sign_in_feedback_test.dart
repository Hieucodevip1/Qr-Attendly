import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';
import 'package:qr_attendly/config/rest_api.dart';

void main() {
  test('auth error mapping distinguishes connectivity and credentials without leaking provider details', () {
    expect(authFailureMessageKey('network-request-failed'), 'authConnectionFailed');
    expect(authFailureMessageKey('auth/network-request-failed',localDemo:true), 'authLocalConnectionFailed');
    expect(authFailureMessageKey('internal-error',localDemo:true), 'authLocalConnectionFailed');
    expect(authFailureMessageKey('wrong-password'), 'authInvalidCredentials');
    expect(authFailureMessageKey('user-not-found'), 'authInvalidCredentials');
    expect(authFailureMessageKey('too-many-requests'), 'authTooManyAttempts');
    expect(authFailureMessageKey('unknown'), 'authEmailLoginFailed');
  });

  for(final brightness in [Brightness.light,Brightness.dark]){
    testWidgets('failed email sign-in shows persistent feedback above submit and clears on edit: $brightness', (tester) async {
      tester.view.physicalSize=const Size(320,640);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var code='network-request-failed';
      var calls=0;
      await tester.pumpWidget(GetMaterialApp(theme:ThemeData(brightness:brightness),
        home:AccountSignIn(emailSignIn:(email,password) async {
          calls++;
          throw FirebaseAuthException(code:code,message:'private raw provider failure');
        },cleanupFailedSignIn:()async{})));
      await tester.pumpAndSettle();
      final inputs=find.byType(TextFormField);
      final submit=find.byKey(const Key('account-sign-in-submit'));
      final feedback=find.byKey(const Key('account-sign-in-feedback'));
      await tester.enterText(inputs.at(0),'student@example.test');
      await tester.enterText(inputs.at(1),'password');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(calls,1);
      expect(feedback,findsOneWidget);
      expect(find.text(RestApiConfig.localDemo?'authLocalConnectionFailed':'authConnectionFailed'),findsOneWidget);
      expect(find.text('private raw provider failure'),findsNothing);
      expect(find.byType(SnackBar),findsNothing);
      expect(tester.getBottomLeft(feedback).dy,lessThan(tester.getTopLeft(submit).dy));
      await tester.ensureVisible(inputs.at(1));
      await tester.enterText(inputs.at(1),'new-password');
      await tester.pumpAndSettle();
      expect(feedback,findsNothing);
      code='invalid-credential';
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(calls,2);
      expect(find.text('authInvalidCredentials'),findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
    });
  }
}
