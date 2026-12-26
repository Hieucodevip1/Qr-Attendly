import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';

const schools = [
  SchoolInfo(id: 'qnu', code: 'QNU', name: 'Đại học Quy Nhơn', countryCode: 'VN'),
  SchoolInfo(id: 'demo-intl', code: 'INTERNATIONAL', name: 'International Demo', countryCode: 'SG'),
  SchoolInfo(id: 'legacy', code: 'OLD', name: 'Unknown school'),
];

void main() {
  test('country and accent-insensitive search use actual school ids', () {
    expect(SchoolCountries.normalize(' sg '), 'SG');
    expect(SchoolCountries.normalize('ZZ'), '');
    expect(filterSchools(schools, query: 'dai hoc quy nhon').single.id, 'qnu');
    expect(filterSchools(schools, query: 'international', country: 'SG').single.id, 'demo-intl');
    expect(filterSchools(schools, query: 'quy nhon', country: 'SG'), isEmpty);
    expect(filterSchools(schools, country: '').single.id, 'legacy');
  });

  testWidgets('picker searches and returns the selected school id', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? selected;
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: AuthSchoolField(
      schools: schools, selectedId: '', onChanged: (id) => selected = id,
    ))));
    await tester.tap(find.text('schoolSearchAction'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'international');
    await tester.pumpAndSettle();
    expect(find.text('International Demo'), findsOneWidget);
    expect(find.text('Đại học Quy Nhơn'), findsNothing);
    await tester.tap(find.text('International Demo'));
    await tester.pumpAndSettle();
    expect(selected, 'demo-intl');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
