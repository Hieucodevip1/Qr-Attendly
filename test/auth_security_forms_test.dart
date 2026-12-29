import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';
import 'package:qr_attendly/views/shared/InitialDemoPasswordPage.dart';
import 'package:qr_attendly/views/shared/PasswordUpdateDialog.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
}

void main() {
  test('initial demo policy is opt-in and validation keeps stronger ordinary policy', () {
    expect(demoInitialPasswordMinimum(8, localDemo: true), 8);
    expect(demoInitialPasswordMinimum(8, localDemo: false), 12);
    expect(demoInitialPasswordMinimum(null, localDemo: true), 12);
    expect(demoInitialPasswordMinimum(1, localDemo: true), 12);
    expect(passwordValidationKey('Test1234', minimum: 8, demoInitial: true), isNull);
    expect(passwordValidationKey('Test1234', minimum: 12, demoInitial: true), isNotNull);
    expect(passwordValidationKey('12345678', minimum: 8, demoInitial: true), 'authPasswordPolicyComposition');
    expect(passwordValidationKey('abcdefghi', minimum: 8, demoInitial: true), 'authPasswordPolicyComposition');
    expect(passwordValidationKey('Test123\x00', minimum: 8, demoInitial: true), isNotNull);
    expect(passwordReminderKey('alice'), isNot(passwordReminderKey('bob')));
    expect(passwordActionMessageKey('RECENT_LOGIN_REQUIRED'), 'authRecentLoginHint');
    expect(passwordActionMessageKey('wrong-password'), 'authReauthFailed');
    expect(passwordActionMessageKey('INVALID_PASSWORD'), 'authNewPasswordRejected');
  });

  for (final theme in [lightmode, darkmode]) {
    test('shared input token contrast and states: ${theme.brightness}', () {
      final decor = theme.inputDecorationTheme;
      final rawFill = decor.fillColor!;
      final fill = rawFill is WidgetStateColor ? rawFill.resolve({}) : rawFill;
      final cursor = theme.textSelectionTheme.cursorColor!;
      final focus = decor.focusedBorder as OutlineInputBorder;
      final error = decor.focusedErrorBorder as OutlineInputBorder;
      expect(contrast(cursor, fill), greaterThanOrEqualTo(4.5));
      expect(contrast(focus.borderSide.color, fill), greaterThanOrEqualTo(3));
      expect(contrast(error.borderSide.color, fill), greaterThanOrEqualTo(3));
      expect(focus.borderSide.width, 2);
      expect(error.borderSide.width, 2);
      expect(contrast(decor.hintStyle!.color!, fill), greaterThanOrEqualTo(4.5));
      final labels = decor.floatingLabelStyle!;
      final focusedLabel = labels is WidgetStateTextStyle ? labels.resolve({WidgetState.focused}) : labels;
      expect(contrast(focusedLabel.color!, fill), greaterThanOrEqualTo(4.5));
      expect(decor.disabledBorder, isNotNull);
      expect(theme.textSelectionTheme.selectionHandleColor, cursor);
    });

    for (final locale in [const Locale('vi','VN'), const Locale('en','US')]) {
      testWidgets('initial change reauth, error, success, narrow keyboard: ${theme.brightness} $locale', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        var calls = 0, finish = 0;
        final attemptedCurrent = <String?>[];
        await tester.pumpWidget(GetMaterialApp(
          translations: AppTranslations(), locale: locale, theme: theme,
          home: InitialPasswordForm(minimum: 8,
            change:(next,current) async {
              calls++; attemptedCurrent.add(current);
              expect(next, 'Test1234');
              if (calls == 1) throw const QrApiException('RECENT_LOGIN_REQUIRED');
              if (calls == 2) throw FirebaseAuthException(code:'wrong-password', message:'raw private detail');
            },
            returnToSignIn: () async { finish++; },
          ),
        ));
        await tester.pumpAndSettle();
        Finder field(String key) => find.descendant(of:find.byKey(Key(key)),matching:find.byType(TextFormField));
        Future<void> enter(String key,String value)async{
          final f=field(key);
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.enterText(f,value);
          await tester.pumpAndSettle();
        }
        final submit=find.byKey(const Key('initial-change-submit'));
        Future<void> pressSubmit()async{
          // Finish focus-driven scrolling before bringing the button into view.
          // Keep the simulated keyboard inset so the small viewport is exercised.
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.ensureVisible(submit);
          await tester.pumpAndSettle();
          expect(submit.hitTestable(), findsOneWidget);
          await tester.tap(submit);
          await tester.pumpAndSettle();
        }
        await enter('initial-new-password','A1short');
        await enter('initial-confirm-password','A1short');
        await pressSubmit();
        expect(calls,0);
        await enter('initial-new-password','Test1234');
        await enter('initial-confirm-password','Not12345');
        await pressSubmit();
        expect(calls,0);
        await enter('initial-confirm-password','Test1234');
        tester.view.viewInsets = const FakeViewPadding(bottom:180);
        await tester.pumpAndSettle();
        await pressSubmit();
        expect(calls,1);
        expect(field('initial-current-password'),findsOneWidget);
        expect(find.byKey(const Key('password-change-success')),findsNothing);
        await enter('initial-current-password','incorrect');
        await pressSubmit();
        expect(calls,2);
        expect(find.text('authReauthFailed'.tr),findsOneWidget);
        expect(find.text('raw private detail'),findsNothing);
        // Current credential is cleared, while new/confirm values stay intact.
        expect(tester.widget<TextField>(find.descendant(of:find.byKey(const Key('initial-current-password')),
          matching:find.byType(TextField))).controller!.text,isEmpty);
        await enter('initial-current-password','actual-current');
        await pressSubmit();
        expect(attemptedCurrent,[null,'incorrect','actual-current']);
        expect(find.byKey(const Key('password-change-success')),findsOneWidget);
        expect(find.byType(TextField),findsNothing);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton,'signIn'.tr));
        await tester.pumpAndSettle();
        expect(finish,1);
        expect(tester.takeException(),isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        Get.reset();
      });
    }
  }

  testWidgets('password visibility toggles without changing the credential', (tester) async {
    final c=TextEditingController();
    addTearDown(c.dispose);
    await tester.pumpWidget(GetMaterialApp(theme:lightmode,home:Scaffold(body:
      AuthPasswordField(controller:c,label:'Password'))));
    final field=find.byType(TextField);
    expect(tester.widget<TextField>(field).obscureText,true);
    await tester.tap(find.byTooltip('authShowPassword'.tr));await tester.pump();
    expect(tester.widget<TextField>(field).obscureText,false);
    await tester.tap(find.byTooltip('authHidePassword'.tr));await tester.pump();
    expect(tester.widget<TextField>(field).obscureText,true);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });

  testWidgets('ordinary password dialog rejects mismatch and waits for confirmed update', (tester) async {
    var calls=0;
    bool? result;
    await tester.pumpWidget(GetMaterialApp(theme:darkmode,home:Scaffold(body:Builder(
      builder:(context)=>FilledButton(onPressed:()async{
        result=await showDialog<bool>(context:context,barrierDismissible:false,
          builder:(_)=>PasswordUpdateDialog(title:'Change',action:'Update',needsCurrent:true,
            submit:(old,next)async{
              calls++;
              if(calls==1)throw FirebaseAuthException(code:'wrong-password');
              expect(old,'correct-current');expect(next,'NewPassword123');
            }));
      },child:const Text('Open')),
    ))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    final fields=find.byType(TextFormField);
    await tester.enterText(fields.at(0),'wrong');
    await tester.enterText(fields.at(1),'NewPassword123');
    await tester.enterText(fields.at(2),'Mismatch123');
    await tester.tap(find.text('Update'));await tester.pumpAndSettle();
    expect(calls,0);expect(result,isNull);
    await tester.enterText(fields.at(2),'NewPassword123');
    await tester.tap(find.text('Update'));await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.text('authReauthFailed'.tr),findsOneWidget);
    expect(result,isNull);
    await tester.enterText(fields.at(0),'correct-current');
    await tester.tap(find.text('Update'));await tester.pumpAndSettle();
    expect(calls,2);expect(result,true);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
