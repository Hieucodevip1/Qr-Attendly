import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

const k46 = SchoolInfo(
  id: 'demo-k46-school', code: 'demo-k46-school',
  name: 'Trường Đại học Quy Nhơn (Demo)', countryCode: 'VN',
  authMode: 'demo_school',
);

void main() {
  for (final fail in [false, true]) {
    testWidgets('school sign-in retries ${fail ? "failed" : "empty"} server catalogue', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;

      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('vi', 'VN'),
        home: SchoolAccountSignIn(loadSchools: () async {
          if (++calls == 1) {
            if (fail) throw StateError('Connection unavailable');
            return <SchoolInfo>[];
          }
          return [k46];
        }),
      ));
      await tester.pumpAndSettle();
      expect(find.text(fail
        ? 'Chưa tải được danh sách trường. Kiểm tra kết nối và thử lại.'
        : 'Chưa có trường nào được cấu hình. Tải lại danh sách để kiểm tra.'), findsOneWidget);
      expect(find.text('Tải lại danh sách trường'), findsOneWidget);
      // Do not show a school picker based on an empty or failed catalogue.
      expect(find.text('Tìm trường của bạn'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('refresh-school-catalogue')));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Tìm trường của bạn'), findsOneWidget);
      await tester.tap(find.text('Tìm trường của bạn'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'quy nhon');
      await tester.pumpAndSettle();
      expect(find.text(k46.name), findsOneWidget);
      await tester.tap(find.text(k46.name));
      await tester.pumpAndSettle();
      expect(find.text(k46.name), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
