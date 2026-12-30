import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

void main(){
  for(final dark in [false,true]){
    testWidgets('V2 personal login is flat, scrollable, and retains actual fields (dark=$dark)',(tester)async{
      tester.view.physicalSize=const Size(320,640);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(GetMaterialApp(
        translations:AppTranslations(),locale:const Locale('vi','VN'),
        theme:ThemeData(brightness:dark?Brightness.dark:Brightness.light),
        builder:(context,child)=>MediaQuery(
          data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.5)),child:child!),
        home:const AccountSignIn(),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('auth-entry-v2-surface')),findsOneWidget);
      expect(find.byType(AuthShell),findsNothing);
      expect(find.byType(AuthBrandMark),findsOneWidget);
      expect(tester.widget<AuthBrandMark>(find.byType(AuthBrandMark)).size,37);
      expect(find.text('email@example.com'),findsOneWidget);
      expect(find.byType(TextFormField),findsNWidgets(2));
      final submit=find.byKey(const Key('account-sign-in-submit'));
      await tester.ensureVisible(submit);
      expect(submit.hitTestable(),findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
    });
  }
  testWidgets('V2 school error retains page heading and retry succeeds',(tester)async{
    var attempts=0;
    await tester.pumpWidget(GetMaterialApp(
      translations:AppTranslations(),locale:const Locale('vi','VN'),
      home:SchoolAccountSignIn(loadSchools:()async{
        if(++attempts==1)throw StateError('offline');
        return const [SchoolInfo(id:'synthetic',code:'synthetic',name:'Synthetic School')];
      }),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-entry-v2-surface')),findsOneWidget);
    expect(find.text('Đăng nhập tài khoản trường'),findsOneWidget);
    expect(find.text('Đăng nhập bằng tài khoản do nhà trường cấp.'),findsOneWidget);
    expect(find.text('Chưa tải được danh sách trường. Kiểm tra kết nối và thử lại.'),findsOneWidget);
    final retry=find.byKey(const ValueKey('refresh-school-catalogue'));
    await tester.ensureVisible(retry);
    await tester.tap(retry);await tester.pumpAndSettle();
    expect(attempts,2);
    expect(find.text('Tìm trường của bạn'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());Get.reset();
  });
  testWidgets('V2 signup maintains real email and password validation fields',(tester)async{
    await tester.pumpWidget(GetMaterialApp(
      translations:AppTranslations(),locale:const Locale('en','US'),
      home:const AccountSignUp(),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-entry-v2-surface')),findsOneWidget);
    expect(find.byType(AuthShell),findsNothing);
    expect(find.byType(TextFormField),findsNWidgets(AccountV2.enabled?4:3));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());Get.reset();
  });
  if(AccountV2.enabled){
    testWidgets('V2 first launch actually shows QIRI then account choices, not a direct personal login',(tester)async{
      tester.view.physicalSize=const Size(390,844);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Object? guide;
      await tester.pumpWidget(GetMaterialApp(
        translations:AppTranslations(),locale:const Locale('vi','VN'),
        initialRoute:'/',
        getPages:[
          GetPage(name:'/',page:()=>WelcomePage(readGuideVersion:()=>guide,markGuideComplete:()async{guide=onboardingGuideVersion;})),
          GetPage(name:'/AccountSignIn',page:()=>const AccountSignIn()),
          GetPage(name:'/AccountSignUp',page:()=>const AccountSignUp()),
        ],
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AccountSignIn),findsNothing);
      expect(find.byType(AuthQiriMark),findsOneWidget);
      expect(find.text('Xin chào, tôi là QIRI!'),findsOneWidget);
      expect(find.byType(AuthBrandMark),findsNothing);
      await tester.tap(find.byKey(const Key('qiri-intro-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Chọn tài khoản'),findsOneWidget);
      expect(find.text('Tài khoản trường'),RestApiConfig.configured?findsOneWidget:findsNothing);
      expect(find.text('Tài khoản cá nhân'),findsOneWidget);
      expect(find.text('Chưa có tài khoản'),findsOneWidget);
      final personal=find.byKey(const ValueKey('onboarding-personal'));
      await tester.ensureVisible(personal);await tester.tap(personal);await tester.pumpAndSettle();
      expect(guide,onboardingGuideVersion);
      expect(find.text('Đăng nhập cá nhân'),findsOneWidget);
      expect(find.text('Sử dụng QR Attendly độc lập, không cần thuộc trường.'),findsOneWidget);
      expect(find.text('Đăng nhập tài khoản trường'),findsNothing);
      expect(find.text('Nhập mật khẩu'),findsOneWidget);
      expect(find.text('Tiếp tục với Google'),findsOneWidget);
      final forgot=find.text('Quên mật khẩu?');
      await tester.ensureVisible(forgot);await tester.tap(forgot);await tester.pumpAndSettle();
      expect(find.byType(AccountRecoveryPage),findsOneWidget);
      expect(find.text('Email đã xác minh'),findsOneWidget);
      expect(find.text('Gửi liên kết đặt lại'),findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());Get.reset();
    });

    if(RestApiConfig.localDemo)testWidgets('V2 school form selects only the single configured local demo school',(tester)async{
      await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('vi','VN'),
        home:SchoolAccountSignIn(loadSchools:()async=>const [
          SchoolInfo(id:'demo-k46-school',code:'k46',name:'Synthetic test school',authMode:'demo_school'),
        ])));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic test school'),findsOneWidget);
      expect(find.text('Tên đăng nhập'),findsOneWidget);
      expect(find.byType(TextFormField),findsNWidgets(2));
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());Get.reset();
    });
  }
}
