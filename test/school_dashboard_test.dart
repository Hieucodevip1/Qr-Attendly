import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';

void main() {
  for (final locale in [const Locale('vi', 'VN'), const Locale('en', 'US')]) {
    for (final role in ['student', 'lecturer']) {
      testWidgets('dashboard $role ${locale.languageCode} navigates on a narrow phone', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var switches = 0;
        var signOuts = 0;
        final grant = SchoolMembership.tryFromMap('${role}__demo-b', {
          'schoolId': 'demo-b', 'role': role, 'status': 'active',
        })!;
        await tester.pumpWidget(GetMaterialApp(
          translations: AppTranslations(),
          locale: locale,
          fallbackLocale: const Locale('en', 'US'),
          supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(brightness: role == 'lecturer' ? Brightness.dark : Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.15)),
            child: child!,
          ),
          home: SchoolDashboard(
            membership: grant, schoolName: 'International Demo School',
            displayName: 'Vũ Đức Hiếu', email: 'student@example.test',
            onSwitchSchool: () => switches++,
            onSignOut: () => signOuts++,
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('International Demo School'), findsOneWidget);
        final greeting = locale.languageCode=='vi'?'Chào Vũ Đức Hiếu!':'Hello, Vũ Đức Hiếu!';
        expect(find.text(greeting), findsOneWidget);
        expect(find.text('96%'), findsNothing);
        await tester.tap(find.byKey(const Key('switch-school')));
        expect(switches, 1);

        final pages = {
          'schedule': (role == 'student' ? 'dashboardSchedule' : 'dashboardTeachingSchedule').tr,
          'qr': role == 'student' ? 'dashboardScan'.tr : locale.languageCode == 'vi' ? 'Lớp học' : 'Classes',
          'attendance': locale.languageCode == 'vi' ? 'Thống kê chuyên cần' : 'Attendance statistics',
          'account': locale.languageCode=='vi'?'Cá nhân':'Profile',
          'home': greeting,
        };
        for (final entry in pages.entries) {
          await tester.tap(find.byKey(ValueKey('nav-${entry.key}')));
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('dashboard-page-${entry.key}')), findsOneWidget);
          // Some titles are also navigation labels. Assert the page itself.
          if(entry.key=='account'){expect(find.text(entry.value),findsWidgets);}else expect(find.descendant(
            of: find.byKey(ValueKey('dashboard-page-${entry.key}')),
            matching: find.text(entry.value),
          ), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        await tester.tap(find.byKey(const Key('open-notifications')));
        await tester.pumpAndSettle();
        expect(find.text('dashboardNotifications'.tr), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Use the actual localized Material back button, not an English tooltip.
        final back = find.byKey(const Key('dashboard-detail-back'));
        expect(back, findsOneWidget);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('dashboard-page-home')), findsOneWidget);
        expect(back, findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('nav-account')));
        await tester.pumpAndSettle();
        // A lazily built tile is not necessarily on-screen. Align its center
        // in the actual account viewport and complete layout before tapping.
        Future<void> tapAccountTile(Key key) async {
          final target = find.byKey(key);
          final scrollable = find.descendant(
            of: find.byKey(const ValueKey('dashboard-page-account')),
            matching: find.byType(Scrollable),
          ).first;
          await tester.scrollUntilVisible(target, 100, scrollable: scrollable);
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(tester.element(target),
            alignment: 0.5, duration: Duration.zero);
          await tester.pumpAndSettle();
          final tappable = target.hitTestable();
          expect(tappable, findsOneWidget, reason: 'Account tile must be tappable: $key');
          await tester.tap(tappable);
          await tester.pumpAndSettle();
        }

        await tapAccountTile(const Key('account-switch-school'));
        expect(switches, 2);
        await tapAccountTile(const Key('dashboard-sign-out'));
        expect(signOuts,0);
        await tester.tap(find.widgetWithText(OutlinedButton,'signOut'.tr).last);
        await tester.pumpAndSettle();
        expect(signOuts, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
