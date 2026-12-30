import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseFirestore;
import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode, defaultTargetPlatform, TargetPlatform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import 'package:qr_attendly/bindings/LectureBindings.dart';
import 'package:qr_attendly/bindings/SharedBindings.dart';
import 'package:qr_attendly/bindings/StudentBindings.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/config/android_device_demo.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/config/production_release.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/SchoolCatalog.dart';

import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/controllers/Shared/ThemeController.dart'; //
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/firebase_options.dart';
import 'package:qr_attendly/views/lecturers/announcementHistory.dart';
import 'package:qr_attendly/views/shared/PrivacyPolicy.dart';
import 'package:qr_attendly/views/shared/TermsConidtion.dart';

// Shared Views
import 'package:qr_attendly/views/shared/Welcome.dart';
import 'package:qr_attendly/views/shared/AccountSignIn.dart';
import 'package:qr_attendly/views/shared/AccountSignUp.dart';
import 'package:qr_attendly/views/shared/AccountWorkspace.dart';
import 'package:qr_attendly/views/shared/Role.dart';
import 'package:qr_attendly/views/shared/Settings.dart';
import 'package:qr_attendly/views/shared/ImportSchedule.dart';
import 'package:qr_attendly/views/shared/TimetableAdmin.dart';
import 'package:qr_attendly/views/shared/Attendance.dart';
import 'package:qr_attendly/views/shared/Notifications.dart';
import 'package:qr_attendly/views/shared/About.dart';

// Student Views
import 'package:qr_attendly/views/students/Dashboard.dart';
import 'package:qr_attendly/views/students/Module.dart';
import 'package:qr_attendly/views/students/Navigation.dart';
import 'package:qr_attendly/views/students/Profile.dart';
import 'package:qr_attendly/views/students/Scanqr.dart';
import 'package:qr_attendly/views/students/Schedule.dart';
import 'package:qr_attendly/views/students/SignHistory.dart';
import 'package:qr_attendly/views/students/SigninStudent.dart';
import 'package:qr_attendly/views/students/SignupStudent.dart';

// Lecture Views
import 'package:qr_attendly/views/lecturers/Dashboard.dart';
import 'package:qr_attendly/views/lecturers/Announcement.dart';
import 'package:qr_attendly/views/lecturers/GenerateQr.dart';
import 'package:qr_attendly/views/lecturers/Profile.dart';
import 'package:qr_attendly/views/lecturers/SigninLecture.dart';
import 'package:qr_attendly/views/lecturers/SignupLecture.dart';
import 'package:qr_attendly/views/lecturers/StudentList.dart';
import 'package:qr_attendly/views/lecturers/SessionQr.dart';
import 'package:qr_attendly/views/lecturers/attendance.dart';
import 'package:qr_attendly/views/lecturers/Navigation.dart';
import 'package:qr_attendly/views/lecturers/Schedule.dart';

//Background initialization in push notification
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (StagingConfig.enabled || RestApiConfig.localDemo || AndroidDeviceDemo.requested) return;
  if (ProductionRelease.enabled) {
    ProductionRelease.validateCurrent(
      firebaseProject: Firebase.apps.isEmpty
          ? DefaultFirebaseOptions.currentPlatform.projectId
          : Firebase.app().options.projectId,
    );
  }
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
  // System notifications contain only a generic alert. Fetch private data after sign-in.
}

//implement global navigation for ontap pushNotification behaviour

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Init Firebase. Placeholder credentials mean this can fail before the real
  // flutterfire config is supplied; keep the UI usable in that case.
  bool firebaseReady = false;
  try {
    if (AndroidDeviceDemo.requested) AndroidDeviceDemo.validateCurrent();
    if (ProductionRelease.enabled) {
      ProductionRelease.validateCurrent(
        firebaseProject: DefaultFirebaseOptions.currentPlatform.projectId,
      );
    }
    if (StagingConfig.enabled) {
      StagingConfig.validate(
        project: StagingConfig.projectId,
        key: StagingConfig.apiKey,
        application: StagingConfig.appId,
        sender: StagingConfig.senderId,
        web: kIsWeb,
        android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        debug: kDebugMode,
        androidLocalDemo: AndroidDeviceDemo.requested,
        production: ProductionRelease.enabled,
        strict: AccountV2.strict,
        localDemo: RestApiConfig.localDemo,
        configuredBase: RestApiConfig.configuredBase,
      );
      await Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: StagingConfig.apiKey,
        appId: StagingConfig.appId,
        messagingSenderId: StagingConfig.senderId,
        projectId: StagingConfig.projectId,
        authDomain: '${StagingConfig.projectId}.firebaseapp.com',
      ));
      final options = Firebase.app().options;
      StagingConfig.verifyFirebase(project: options.projectId,
        application: options.appId, key: options.apiKey,
        sender: options.messagingSenderId);
    } else if (RestApiConfig.localDemo) {
      // Native mode is separately guarded and uses a different Android package.
      if ((!kIsWeb && !AndroidDeviceDemo.requested) || !AccountV2.enabled) {
        throw StateError('Local demo requires Flutter Web or explicit Android debug QA.');
      }
      if (AndroidDeviceDemo.requested) {
        await Firebase.initializeApp(options: const FirebaseOptions(
          apiKey: AndroidDeviceDemo.apiKey,
          appId: AndroidDeviceDemo.appId,
          messagingSenderId: AndroidDeviceDemo.sender,
          projectId: RestApiConfig.demoProject,
          storageBucket: 'demo-qr-attendly.invalid',
        ));
        final options = Firebase.app().options;
        AndroidDeviceDemo.verifyFirebase(project: options.projectId,
          app: options.appId, key: options.apiKey);
        // Disable FlutterFire's automatic Android emulator host substitution.
        // Physical phones use adb reverse; all connections stay on loopback.
        await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099,
          automaticHostMapping: false);
        FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8188,
          automaticHostMapping: false);
      } else {
        await Firebase.initializeApp(options: const FirebaseOptions(
          apiKey: 'demo-api-key',
          appId: '1:123456789012:web:0000000000000000000000',
          messagingSenderId: '123456789012',
          projectId: RestApiConfig.demoProject,
          authDomain: 'demo-qr-attendly.firebaseapp.com',
        ));
        if (Firebase.app().options.projectId != RestApiConfig.demoProject) {
          throw StateError('Unexpected demo project.');
        }
        await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
        FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8188);
      }
    } else {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      if (ProductionRelease.enabled) {
        ProductionRelease.validateCurrent(firebaseProject: Firebase.app().options.projectId);
      }
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    }
    firebaseReady = true;
  } catch (error) {
    if (AndroidDeviceDemo.requested) {
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('Android USB demo unavailable. Use the synthetic debug APK and start the loopback emulators.'),
      )))));
      return;
    }
    if (ProductionRelease.enabled) {
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('Ứng dụng tạm thời chưa khả dụng. Vui lòng liên hệ quản trị viên.\nApplication unavailable. Please contact your administrator.'),
      )))));
      return;
    }
    if (StagingConfig.enabled) {
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('Staging unavailable. Check the isolated project configuration.'),
      )))));
      return;
    }
    if (RestApiConfig.localDemo) {
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('Local demo unavailable. Start the Auth, Firestore and Functions emulators; use Chrome with QR_ACCOUNT_V2=true.'),
      )))));
      return;
    }
    debugPrint('Firebase initialization skipped: $error');
  }
  await GetStorage.init();

  Get.put(UserSessionController());
  Get.put(ThemeController()); // ✅ Inject ThemeController
  Get.put(LocaleController()); // Language setting (English / Vietnamese)
  Get.put(SemesterController(), permanent: true); // Active semester (TKB)
  // Auth and role check
  final box = GetStorage();
  var user = firebaseReady ? FirebaseAuth.instance.currentUser : null;
  if (StagingConfig.enabled && user != null) {
    var allowed = false;
    try {
      final token = await user.getIdTokenResult(true);
      allowed = StagingConfig.isTester(user.uid, user.email ?? '',
          user.emailVerified, token.claims?['qr_staging_tester']);
    } catch (_) { /* Fail closed if the invitation cannot be validated. */ }
    if (!allowed) {
      await FirebaseAuth.instance.signOut();
      user = null;
    }
  }
  final role = box.read('role');
  // The isolated Android QA app must exercise the same V2 entry flow as the normal app.
  String initialRoute = StagingConfig.enabled ? '/AccountSignIn' : '/';
  if (user != null && AccountV2.enabled) {
    // Restore identity, not a cached authorization scope.
    await box.remove('role');
    await box.remove('schoolId');
    initialRoute = '/AccountWorkspace';
  } else if (user != null && role != null) {
    if (role == 'student') {
      initialRoute = '/StudentNavigation';
    } else if (role == 'lecture') {
      initialRoute = '/LectureNavigation';
    }
  }

  runApp(MyApp(initialRoute: initialRoute)); //
}

class MyApp extends StatelessWidget {
  final String initialRoute;
  const MyApp({super.key, required this.initialRoute});

  @override
  Widget build(BuildContext context) {
    final themeController = Get.find<ThemeController>(); // Get theme controller
    final localeController = Get.find<LocaleController>();

    return Obx(
      () => GetMaterialApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: appMessengerKey,
        debugShowCheckedModeBanner: false,
        initialRoute: initialRoute, // ← Dynamic
        locale: localeController.currentLocale.value,
        fallbackLocale: LocaleController.englishLocale,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          LocaleController.vietnameseLocale,
          LocaleController.englishLocale,
        ],
        translations: AppTranslations(),
        theme: lightmode,
        darkTheme: darkmode, // Optional: customize your dark theme here
        themeMode:
            themeController.isDarkMode.value ? ThemeMode.dark : ThemeMode.light,
        getPages: [
          // Shared
          GetPage(name: '/', page: () => StagingConfig.enabled ? const AccountSignIn() : WelcomePage()),
          GetPage(name: '/AccountSignIn', page: () => const AccountSignIn()),
          if (AccountV2.enabled) ...[
            GetPage(name: '/AccountSignUp', page: () => StagingConfig.enabled ? const AccountSignIn() : const AccountSignUp()),
            GetPage(name: '/AccountWorkspace', page: () => const AccountWorkspace()),
          ],
          GetPage(name: '/Settings', page: () => Settings()),
          GetPage(name: '/ImportSchedule', page: () => const ImportSchedule()),
          GetPage(name: '/SchoolCatalog', page: () => const SchoolCatalog()),
          GetPage(
            name: '/TimetableAdmin',
            page: () => TimetableAdmin(),
            binding: TimetableAdminBinding(),
          ),
          GetPage(name: '/Notification', page: () => Notifications()),
          GetPage(name: '/About', page: () => AboutAppPage()),
          GetPage(name: '/PrivacyPolicy', page: () => PrivacyPolicy()),
          GetPage(name: '/TermsConditions', page: () => TermsCondition()),
          GetPage(
            name: '/Role',
            page: () => Role(),
            binding: RoleBinding(),
            transition: Transition.cupertino,
          ),

          // Students
          GetPage(name: '/StudentDashboard', page: () => StudentDashboard()),
          GetPage(name: '/StudentNavigation', page: () => StudentNavigation()),
          GetPage(name: '/Signin_student', page: () => StagingConfig.enabled ? const AccountSignIn() : SigninStudent()),
          GetPage(name: '/Signup_student', page: () => StagingConfig.enabled ? const AccountSignIn() : AccountV2.enabled ? const AccountSignUp() : SignupStudent()),
          GetPage(name: '/Student_Profile', page: () => ProfileStudent()),
          GetPage(
            name: '/Modules',
            page: () => Modules(),
            binding: ModuleBinding(),
          ),
          GetPage(
            name: '/StudentSchedule',
            page: () => StudentSchedule(),
            binding: StudentScheduleBinding(),
          ),
          GetPage(
            name: '/SignHistory',
            page: () => SignHistory(),
            transition: Transition.cupertino,
            binding: SignHistoryBinding(),
          ),
          GetPage(
            name: '/StudentAttendance',
            page: () => StudentAttendance(),
            binding: StudentAttendanceBinding(),
          ),
          GetPage(
            name: '/Scanqr',
            page: () => Scanqr(),
            binding: ScanqrBinding(),
          ),

          // Lectures
          GetPage(name: '/LectureDashboard', page: () => LectureDashboard()),
          GetPage(name: '/LectureNavigation', page: () => LectureNavigation()),
          GetPage(name: '/Signin_lecture', page: () => StagingConfig.enabled ? const AccountSignIn() : SigninLecture()),
          GetPage(name: '/Signup_lecture', page: () => StagingConfig.enabled ? const AccountSignIn() : AccountV2.enabled ? const AccountSignUp() : SignupLecture()),
          GetPage(name: '/Lecture_Profile', page: () => ProfileLecture()),
          GetPage(name: '/GenerateQr', page: () => GenerateQr()),
          GetPage(name: '/Announcement', page: () => Announcement()),
          GetPage(
            name: '/AnnouncementHistory',
            page: () => Announcementhistory(),
          ),
          GetPage(
            name: '/StudentList',
            page: () => StudentList(),
            binding: LectureStudentListBinding(),
          ),
          GetPage(
            name: '/LectureAttendance',
            page: () => LectureAttendance(),
            binding: LectureAttendanceBinding(),
          ),
          GetPage(
            name: '/LectureSchedule',
            page: () => LectureSchedule(),
            binding: LectureSheduleBinding(),
          ),
          GetPage(
            name: '/SessionQr',
            page: () => SessionQr(),
            binding: SessionQrBinding(),
          ),
        ],
      ),
    );
  }
}
