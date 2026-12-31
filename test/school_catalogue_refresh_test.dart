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
    testWidgets('school picker sheet reloads ${fail ? "failed" : "empty"} catalogue from "Làm mới danh sách"', (tester) async {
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
      // The login page keeps a clean form: no reload text or error banner.
      expect(find.text('Tìm trường của bạn'), findsOneWidget);
      expect(find.text('Tải lại danh sách trường'), findsNothing);
      expect(find.byKey(const ValueKey('refresh-school-catalogue')), findsNothing);

      // Open the picker sheet: catalogue error/empty state lives inside it.
      await tester.tap(find.text('Tìm trường của bạn'));
      await tester.pumpAndSettle();
      expect(find.text(fail
        ? 'Chưa tải được danh sách trường. Kiểm tra kết nối và thử lại.'
        : 'Chưa có trường nào được cấu hình. Tải lại danh sách để kiểm tra.'), findsOneWidget);
      expect(find.text('Làm mới danh sách'), findsOneWidget);
      expect(find.text('Tên trường'), findsOneWidget);
      expect(find.text('Quốc gia'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('refresh-school-catalogue')));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text(k46.name), findsOneWidget);
      await tester.enterText(find.byKey(const Key('school-search-field')), 'quy nhon');
      await tester.pumpAndSettle();
      expect(find.text(k46.name), findsOneWidget);
      await tester.tap(find.text(k46.name));
      await tester.pumpAndSettle();
      // Sheet closed and the centered school field shows the selection.
      expect(find.byKey(const Key('school-search-field')), findsNothing);
      expect(find.text(k46.name), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
