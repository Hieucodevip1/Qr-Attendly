import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/models/PlatformOperations.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/AttendanceV2Components.dart';
import 'package:qr_attendly/views/shared/PlatformAdminPages.dart';
import 'package:qr_attendly/views/shared/SchoolAttendanceMonitorPage.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

const capturePreviews = bool.fromEnvironment('QR_CAPTURE_WORKSPACE_PREVIEWS');
const school = 'Trường đại học kiểm thử (Demo)';
final fixtureNow = DateTime.utc(2026, 12, 29, 6);
void noop() {}

ApiSchedule fixtureSchedule(String role) => ApiSchedule(
  schoolId: 'ui-fixture', role: role, source: 'demo',
  timeZone: 'Asia/Ho_Chi_Minh', weekStart: '2026-12-28', weekEnd: '2027-01-04',
  serverNow: fixtureNow, termWeek: 18, termWeeks: 22, currentTermWeek: 18,
  sessions: [
    ApiScheduleSession(id: 'fixture-am', title: 'Kiểm thử phần mềm', room: 'A5.05',
      startAt: DateTime.utc(2026, 12, 29), endAt: DateTime.utc(2026, 12, 29, 1, 40),
      courseCode: 'TEST-101', lecturerName: 'Giảng viên minh họa', sectionCode: 'DEMO-01',
      academicYear: '2026-2027', semester: 'HK1', academicWeek: 19,
      periodStart: 1, periodEnd: 2, credits: 3,
      studentAttendance: role == 'student'
          ? const StudentLessonAttendance(status: 'present', hasRounds: true) : null),
    ApiScheduleSession(id: 'fixture-pm', title: 'Lập trình Game', room: 'A7.309',
      startAt: DateTime.utc(2026, 12, 29, 7), endAt: DateTime.utc(2026, 12, 29, 8, 40),
      courseCode: 'GAME-101', lecturerName: 'Giảng viên minh họa', sectionCode: 'DEMO-02',
      academicYear: '2026-2027', semester: 'HK1', academicWeek: 19,
      periodStart: 7, periodEnd: 8, credits: 3),
  ],
);

/// Real Flutter routes in a disconnected test shell; populated timetable, QR
/// and management components use strictly synthetic models. No sign-in, real
/// Firebase data, credentials, camera, or operational QR token is used here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Directory? prefs;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  if (capturePreviews) {
    setUpAll(() async {
      prefs = Directory.systemTemp.createTempSync('qr-workspace-previews-');
      messenger.setMockMethodCallHandler(pathProvider, (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') return prefs!.path;
        throw MissingPluginException(call.method);
      });
      await GetStorage.init();
    });
    tearDownAll(() {
      messenger.setMockMethodCallHandler(pathProvider, null);
      prefs?.deleteSync(recursive: true);
    });
  }
  testWidgets('review real V2 routes, synthetic data components and compact layout', (tester) async {
    // Deliberate fail-closed UI-only review: no remote API, even if a runner
    // accidentally supplies production environment data.
    expect(RestApiConfig.configured, isFalse);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/v2-workspace-previews')..createSync(recursive: true);
    await tester.runAsync(() async {
      final loader = FontLoader('ReviewSans');
      for (final style in ['Regular', 'Bold']) {
        final match = Process.runSync('fc-match', ['-f', '%{file}', 'sans-serif:style=$style']);
        final font = File((match.stdout as String).trim());
        if (match.exitCode != 0 || !font.existsSync()) throw StateError('CI font unavailable');
        loader.addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
      }
      await loader.load();
      var icons = File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf');
      var parent = File(Platform.resolvedExecutable).parent;
      for (var i = 0; i < 9 && !icons.existsSync(); i++) {
        icons = File('${parent.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
        parent = parent.parent;
      }
      if (!icons.existsSync()) throw StateError('CI Material Icons unavailable');
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    });
    final boundary = GlobalKey();
    double scale = 1;
    bool dark = false;
    bool phoneInsets = false;
    Future<void> mount(Widget screen) async {
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
      Get.put(LocaleController());
      final base = dark ? darkmode : lightmode;
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(), locale: const Locale('vi', 'VN'),
        fallbackLocale: const Locale('en', 'US'),
        supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.copyWith(textTheme: base.textTheme.apply(fontFamily: 'ReviewSans'),
          primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'ReviewSans'),
          // Explicit AppBar styles do not inherit the test theme's font family.
          // Apply the same loaded font without changing the production theme.
          appBarTheme:base.appBarTheme.copyWith(
            titleTextStyle:base.appBarTheme.titleTextStyle?.copyWith(fontFamily:'ReviewSans'),
            toolbarTextStyle:base.appBarTheme.toolbarTextStyle?.copyWith(fontFamily:'ReviewSans'))),
        builder: (context, child) {
          final insets=phoneInsets?const EdgeInsets.only(top:24,bottom:24):EdgeInsets.zero;
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale),
              padding:insets,viewPadding:insets),
            child: RepaintBoundary(key: boundary, child: child!));
        },
        home: screen,
      ));
      await tester.runAsync(() async {
        await precacheImage(const AssetImage('assets/icons/logos/appLogo.png'), boundary.currentContext!);
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> snap(String name) async {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: name);
      await expectLater(find.byKey(boundary), matchesGoldenFile('../build/v2-workspace-previews/$name.png'));
      expect(File('${output.path}/$name.png').lengthSync(), greaterThan(1000), reason: name);
    }

    Future<void> tap(Key key) async {
      final target = find.byKey(key);
      expect(target, findsOneWidget);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Widget dashboard(String role) => SchoolDashboard(
      membership: SchoolMembership.tryFromMap(SchoolMembershipRequest.requestId('ui-fixture', role),
        {'schoolId': 'ui-fixture', 'role': role, 'status': 'active'})!,
      schoolName: school, displayName: role == 'student' ? 'Sinh viên Demo' : 'Giảng viên Demo',
      onSwitchSchool: noop, onSignOut: noop,
    );

    Widget component(String title, List<Widget> widgets) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: WorkspaceDetailList(children: widgets),
    );

    for (final compact in [false, true]) {
      tester.view.physicalSize = compact ? const Size(320, 700) : const Size(390, 844);
      scale = compact ? 1.15 : 1;
      for (final role in ['student', 'lecturer']) {
        await mount(dashboard(role));
        await snap('${role}-home${compact ? '-compact' : ''}');
        await tap(const Key('open-utilities'));
        if (!compact) await snap('$role-utilities');
        final back = find.byType(BackButton);
        expect(back, findsOneWidget);
        await tester.tap(back);
        await tester.pumpAndSettle();
        for (final page in ['schedule', 'qr', 'attendance', 'account']) {
          await tap(ValueKey('nav-$page'));
          expect(find.byKey(ValueKey('dashboard-page-$page')), findsOneWidget);
          if (!compact || page == 'account') {
            await snap('$role-$page${compact ? '-compact' : ''}');
          }
        }
        await mount(component(role == 'student' ? 'Lịch học' : 'Lịch dạy', [
          SchoolWeekSchedule(schedule: fixtureSchedule(role), schoolName: school,
            weekOffset: 18, onWeekChanged: (_) {}, onRefresh: noop, now: fixtureNow),
        ]));
        expect(find.text('Kiểm thử phần mềm'), findsOneWidget);
        if (!compact) await snap('$role-timetable-fixture');
        // Exercise the actual lesson route, rather than only standalone cards.
        await tap(const Key('tt-session-fixture-am'));
        expect(find.byKey(const Key('tt-detail-back')), findsOneWidget);
        if (!compact) await snap('$role-lesson-fixture');
      }
    }

    tester.view.physicalSize = const Size(390, 844);
    scale = 1;
    await mount(component('Buổi học tiếp theo', [
      WorkspaceNextLessonCard(heading:'Buổi học tiếp theo',title:'Lập trình Game',
        time:'14:00 – 15:40',room:'A7.309',attendanceLabel:'Quét QR',
        scheduleLabel:'Xem lịch',attendanceIcon:Icons.qr_code_scanner_rounded,
        onAttendance:noop,onSchedule:noop),
    ]));
    await snap('student-next-lesson-fixture');
    await mount(component('QR điểm danh · Minh họa', [
      AttendanceDynamicQrCard(token: 'qra1.${List.filled(32, 'a').join()}.123.${List.filled(64, 'b').join()}',
        remainingSeconds: 272, qrSeconds: 13, onRefresh: noop),
      const SizedBox(height: 12),
      AttendanceSnapshotCard(snapshot: AttendanceLessonSnapshot(checkedIn: 35, total: 42,
        receivedAt: fixtureNow), loading: false, failed: false),
    ]));
    await snap('lecturer-qr-fixture');
    await mount(component('Kết quả điểm danh · Minh họa', [
      AttendanceReceiptCard(receipt: AttendanceCheckIn(lessonId: 'fixture-am', lessonTitle: 'Kiểm thử phần mềm',
        sessionId: 'fixture-session', status: 'present', recordedAt: fixtureNow, alreadyRecorded: false),
        onDone: noop, onAgain: noop),
    ]));
    await snap('student-receipt-fixture');

    // The full management route still enforces its server grant; review its
    // actual page-level unavailable state and its actual data components
    // separately, rather than adding a test bypass to production authorization.
    await mount(const SchoolAttendanceMonitorPage(uid: '', schoolId: 'ui-fixture', schoolName: school));
    await snap('school-monitor-unavailable');
    await mount(Scaffold(body: PlatformOverviewPage(uid: '', onSchools: noop,
      onAccounts: noop, onSystem: noop, onAudit: noop)));
    await snap('platform-overview-unavailable');
    const lesson = SchoolDayLesson(id: 'fixture-am', title: 'Kiểm thử phần mềm',
      course: 'TEST-101', section: 'DEMO-01', room: 'A5.05', start: '07:00', end: '08:40',
      status: 'open', studentCount: 42);
    await mount(component('Điểm danh toàn trường · Minh họa', [
      WorkspaceMetricGrid(metrics: schoolDayMetrics([lesson], loaded: true)),
      const SizedBox(height: 12),
      SchoolDayLessonCard(lesson: lesson, confirmed: 35, onLoad: noop),
    ]));
    await snap('school-monitor-fixture');
    await mount(component('Quản trị hệ thống · Minh họa', [
      WorkspaceMetricGrid(metrics: platformOverviewMetrics(
        PlatformAnalytics(from: fixtureNow.subtract(const Duration(days: 30)), to: fixtureNow,
          counts: const {'registeredSchools': 2, 'profileAccounts': 35}),
        PlatformOperations(checkedAt: fixtureNow, workers: const [], responseMs: 24,
          deletionQueue: const PlatformBoundedCount(0, false)))),
      const SizedBox(height: 12),
      PlatformSchoolCard(school: const PlatformSchoolSummary(id: 'ui-fixture', name: school,
        country: 'VN', status: 'active', configured: true, syncStatus: 'success', stale: false, circuitOpen: false)),
    ]));
    await snap('platform-metrics-fixture');
    dark = true;
    await mount(dashboard('student'));
    await snap('student-home-dark');

    // Test a normal Android-sized viewport with system safe insets, and
    // a Windows-sized logical viewport with the real desktop navigation.
    dark=false;
    phoneInsets=true;
    tester.view.physicalSize=const Size(360,800);
    await mount(dashboard('student'));
    await snap('student-home-safe-area');
    await tap(const Key('nav-account'));
    await snap('student-account-safe-area');
    phoneInsets=false;
    tester.view.physicalSize=const Size(1280,800);
    await mount(dashboard('student'));
    await snap('student-home-desktop');
    await tap(const Key('nav-account'));
    await snap('student-account-desktop');
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  }, skip: !capturePreviews, timeout: const Timeout(Duration(minutes: 4)));
}
