import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/InitialPasswordNoticeSheet.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';

Widget _app(Widget home) => GetMaterialApp(
  translations: AppTranslations(),
  locale: const Locale('vi', 'VN'),
  fallbackLocale: const Locale('en', 'US'),
  supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
  });

  testWidgets('initial password notice shows the design content and returns the chosen action', (tester) async {
    String? result;
    await tester.pumpWidget(_app(Builder(builder: (context) => Scaffold(
      body: Center(child: ElevatedButton(
        onPressed: () async { result = await InitialPasswordNoticeSheet.show(context); },
        child: const Text('open'),
      )),
    ))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Bảo vệ tài khoản'), findsOneWidget);
    expect(find.text('Bạn đang đăng nhập bằng mật khẩu khởi tạo trong bản demo. Bạn có thể đổi ngay hoặc thiết lập sau.'), findsOneWidget);
    expect(find.text('Đổi mật khẩu ngay'), findsOneWidget);
    expect(find.text('Thiết lập sau'), findsOneWidget);
    expect(find.text('Không nhắc lại lời nhắc demo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('initial-password-never')));
    await tester.pumpAndSettle();
    expect(result, InitialPasswordNoticeAction.never);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });

  testWidgets('home shows the password notice sheet for initial-password accounts', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final grant = SchoolMembership.tryFromMap('student__demo-b', {
      'schoolId': 'demo-b', 'role': 'student', 'status': 'active',
    })!;
    await tester.pumpWidget(_app(SchoolDashboard(
      membership: grant, schoolName: 'Trường Đại học Quy Nhơn (Demo)',
      accountUid: 'demo-k46-student-04', displayName: 'Vũ Đức Hiếu',
      email: 'k46-student-04@example.test', initialPasswordNotice: true,
      onSwitchSchool: () {},
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('initial-password-notice')), findsOneWidget);
    expect(find.text('Bảo vệ tài khoản'), findsOneWidget);
    await tester.tap(find.byKey(const Key('initial-password-later')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('initial-password-notice')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
