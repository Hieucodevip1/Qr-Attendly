import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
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
    expect(find.byType(TextFormField),findsNWidgets(3));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());Get.reset();
  });
}
