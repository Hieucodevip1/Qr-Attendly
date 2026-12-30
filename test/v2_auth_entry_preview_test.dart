import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';

const _capture=bool.fromEnvironment('QR_CAPTURE_AUTH_PREVIEWS');

/// Render the actual Flutter widgets on a 390x844 logical viewport, never the
/// HTML prototype. Use a real CI font rather than the widget-test Ahem font.
/// Android fonts and system chrome can still differ from these review images.
void main(){
  testWidgets('capture the six V2 authentication review images',(tester)async{
    expect(AccountV2.strict,isTrue);
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output=Directory('build/v2-entry-previews')..createSync(recursive:true);
    // Construct and resolve all font futures in the same real-async zone.
    // A future created in the widget test's fake clock can otherwise block
    // FontLoader.load indefinitely inside runAsync.
    await tester.runAsync(() async {
      final fontLoader=FontLoader('ReviewSans');
      for(final style in ['Regular','Bold']){
        final match=Process.runSync('fc-match',['-f','%{file}','sans-serif:style=$style']);
        final font=File((match.stdout as String).trim());
        if(match.exitCode!=0||!font.existsSync())throw StateError('CI review font was not found.');
        fontLoader.addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
      }
      await fontLoader.load();
    });
    expect(tester.takeException(),isNull);
    final boundaryKey=GlobalKey();
    Widget app(Widget child)=>GetMaterialApp(
      locale:const Locale('vi','VN'),translations:AppTranslations(),
      theme:ThemeData(fontFamily:'ReviewSans',useMaterial3:true),
      builder:(_,widget)=>RepaintBoundary(key:boundaryKey,child:widget!),
      home:child,
    );

    Future<void> capture(String name)async{
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      // Use Flutter's golden renderer in update mode: these are review images
      // of actual widgets, not a claim of pixel equality with the web design.
      await expectLater(find.byKey(boundaryKey),
        matchesGoldenFile('../build/v2-entry-previews/$name.png'));
      expect(File('${output.path}/$name.png').lengthSync(),greaterThan(1000));
    }

    Future<void> mount(Widget child)async{
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
      Get.put(LocaleController());
      await tester.pumpWidget(app(child));
      await tester.pumpAndSettle();
    }

    await mount(WelcomePage(readGuideVersion:()=>null,markGuideComplete:()async{}));
    await capture('01-qiri-welcome');
    await tester.tap(find.byKey(const Key('qiri-intro-continue')));
    await capture('02-account-choice');

    await mount(const AccountSignIn());
    await capture('03-personal-login');

    await mount(SchoolAccountSignIn(loadSchools:()async=>const [
      SchoolInfo(id:'demo-k46-school',code:'k46',name:'Trường Đại học Quy Nhơn (Demo)',countryCode:'VN',authMode:'demo_school'),
    ]));
    await capture('04-school-login');

    await mount(const AccountSignUp());
    await capture('05-register');

    await mount(const AccountRecoveryPage());
    await capture('06-recovery');
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  },skip:!_capture);
}
