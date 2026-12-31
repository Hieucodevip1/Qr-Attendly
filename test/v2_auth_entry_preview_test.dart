import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';
import 'package:qr_attendly/views/shared/AccountTypePage.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/views/shared/Welcome.dart';
import 'package:qr_attendly/views/shared/RecoverPasswordPage.dart';

const _capture=bool.fromEnvironment('QR_CAPTURE_AUTH_PREVIEWS');

/// Render the actual Flutter widgets on a 390x844 logical viewport, never the
/// HTML prototype. Use a real CI font rather than the widget-test Ahem font.
/// Android fonts and system chrome can still differ from these review images.
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  Directory? preferencesDir;
  if(_capture){
    // The widget-test runner has no Android path_provider plugin. Give the
    // real locale controller an isolated temporary preferences directory,
    // initialized before entering the widget test's fake async zone.
    const channel=MethodChannel('plugins.flutter.io/path_provider');
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUpAll(() async {
      preferencesDir=Directory.systemTemp.createTempSync('qr-v2-preview-');
      messenger.setMockMethodCallHandler(channel,(call)async{
        if(call.method=='getApplicationDocumentsDirectory')return preferencesDir!.path;
        throw MissingPluginException(call.method);
      });
      await GetStorage.init();
    });
    tearDownAll(() {
      messenger.setMockMethodCallHandler(channel,null);
      preferencesDir?.deleteSync(recursive:true);
    });
  }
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
      final fontLoader=FontLoader('Inter');
      for(final file in ['Inter_400Regular.ttf','Inter_700Bold.ttf']){
        final font=File('assets/fonts/$file');
        if(!font.existsSync())throw StateError('Bundled V2 font unavailable');
        fontLoader.addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
      }
      await fontLoader.load();
      // Flutter golden tests normally use Ahem, including for icon glyphs.
      // Load the real Material Icons asset produced by the Flutter test build.
      var icons=File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf');
      if(!icons.existsSync()){
        Directory parent=File(Platform.resolvedExecutable).parent;
        for(var i=0;i<9&&!icons.existsSync();i++){
          icons=File('${parent.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
          parent=parent.parent;
        }
      }
      if(!icons.existsSync())throw StateError('Material Icons review font not found.');
      final iconLoader=FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await iconLoader.load();
    });
    expect(tester.takeException(),isNull);
    final boundaryKey=GlobalKey();
    Widget app(Widget child)=>GetMaterialApp(
      locale:const Locale('vi','VN'),translations:AppTranslations(),
      theme:lightmode,
      builder:(_,widget)=>RepaintBoundary(key:boundaryKey,child:widget!),
      getPages: [GetPage(name:'/AccountType', page:()=>const AccountTypePage())],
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
      // Decode the real app logo before taking any screenshot, so the first
      // frame that uses it does not show an empty asset placeholder.
      await tester.runAsync(()async{
        await precacheImage(const AssetImage('assets/icons/logos/appLogo.png'),
          boundaryKey.currentContext!);
      });
      await tester.pumpAndSettle();
    }

    await mount(const WelcomePage());
    await capture('01-qiri-welcome');
    await tester.tap(find.byKey(const Key('welcome-continue')));
    await capture('02-account-choice');

    await mount(const AccountSignIn());
    await capture('03-personal-login');

    await mount(SchoolAccountSignIn(loadSchools:()async=>const [
      SchoolInfo(id:'demo-k46-school',code:'k46',name:'Trường Đại học Quy Nhơn (Demo)',countryCode:'VN',authMode:'demo_school'),
    ]));
    await capture('04-school-login');
    await tester.tap(find.text('Tìm trường của bạn'));
    await capture('04b-school-picker');
    await tester.tap(find.byKey(const ValueKey('refresh-school-catalogue')));
    await capture('04c-school-picker-refresh');
    await tester.enterText(find.byKey(const Key('school-search-field')), 'khong co truong');
    await capture('04d-school-picker-empty');

    await mount(const AccountSignUp());
    await capture('05-register');

    await mount(const RecoverPasswordPage());
    await capture('06-recovery');
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  },skip:!_capture);
}
