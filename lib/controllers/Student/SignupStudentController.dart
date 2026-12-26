import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import '../../models/SignupStudentModel.dart';
import '../../models/UserScope.dart';
import '../../services/OrgService.dart';

import '../../utils/showAlert.dart'; // ✅ Import your reusable alert

class SignupStudentController extends GetxController {
  final formKey = GlobalKey<FormState>();

  final registrationNumber = TextEditingController();
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  var schools = <SchoolInfo>[].obs;
  var selectedSchoolId = UserScope.defaultSchoolId.obs;
  var selectedSchoolName = ''.obs;

  var selectedCourse = ''.obs;
  var selectedYear = ''.obs;
  var selectedClass = ''.obs;

  var courses = <String>[].obs;
  var years = <String>[].obs;
  var classes = <String>[].obs;
  var facultyNameOfClass = ''.obs;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  var obscurePassword = true.obs;
  var obscureConfirmPassword = true.obs;

  StreamSubscription<List<SchoolInfo>>? _schoolsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _classesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _catalogueSub;
  Worker? _schoolWorker;
  Worker? _classWorker;

  List<ScheduleSessionLite> _sessions = [];
  List<ClassInfo> _catalogue = [];

  String get contextSchoolName => selectedSchoolName.value.isNotEmpty
      ? selectedSchoolName.value
      : selectedSchoolId.value;

  String get contextFacultyName => facultyNameOfClass.value;

  @override
  void onInit() {
    super.onInit();
    _schoolsSub = OrgService.watchSchools().listen((list) {
      schools.assignAll(list);
      if (selectedSchoolName.value.isEmpty) {
        final match = list.where((s) => s.id == selectedSchoolId.value);
        if (match.isNotEmpty) {
          selectedSchoolName.value = match.first.name;
        } else if (list.isNotEmpty) {
          selectedSchoolName.value = list.first.name;
          selectedSchoolId.value = list.first.id;
        }
      }
    }, onError: (_) {});

    fetchCourses();
    _listenClasses();

    // Reset selectedYear when selectedCourse changes
    ever(selectedCourse, (_) {
      selectedYear.value = ''; // Clear selected year
      fetchYearsForCourse(); // Reload year list
    });

    _schoolWorker = ever(selectedSchoolId, (_) {
      selectedClass.value = '';
      facultyNameOfClass.value = '';
      _rebuildClasses();
    });
    _classWorker = ever(selectedClass, (_) => _refreshFacultyName());
  }

  void selectSchoolByName(String? value) {
    if (value == null || value.isEmpty) return;
    for (final s in schools) {
      if (s.name == value) {
        selectedSchoolName.value = s.name;
        selectedSchoolId.value = s.id;
        return;
      }
    }
  }

  void fetchCourses() {
    _firestore.collection('courses').snapshots().listen((snapshot) {
      courses.value =
          snapshot.docs.map((doc) => doc['name'] as String).toList();
    }, onError: (_) {});
  }

  /// Class list comes from both the class catalogue and timetable sessions of
  /// the selected school, so students can pick their real class code.
  void _listenClasses() {
    _classesSub = _firestore
        .collection('schedule_sessions')
        .snapshots()
        .listen((snapshot) {
      _sessions = snapshot.docs
          .map(
            (doc) => ScheduleSessionLite(
              maLop: (doc.data()['maLop'] ?? '').toString().trim(),
              schoolId: OrgService.schoolIdOf(doc.data()),
            ),
          )
          .toList();
      _rebuildClasses();
    }, onError: (_) {});

    _catalogueSub = _firestore
        .collection('classes')
        .snapshots()
        .listen((snapshot) {
      _catalogue = snapshot.docs
          .map(
            (doc) => ClassInfo(
              maLop: (doc.data()['maLop'] ?? doc.id).toString().trim(),
              facultyId: (doc.data()['facultyId'] ?? '').toString().trim(),
              schoolId: OrgService.schoolIdOf(doc.data()),
            ),
          )
          .toList();
      _rebuildClasses();
    }, onError: (_) {});
  }

  void _rebuildClasses() {
    final schoolId = selectedSchoolId.value;
    final set = <String>{
      for (final s in _sessions)
        if (s.schoolId == schoolId && s.maLop.isNotEmpty) s.maLop,
      for (final c in _catalogue)
        if (c.schoolId == schoolId && c.maLop.isNotEmpty) c.maLop,
    };
    classes.value = set.toList()..sort();
    _refreshFacultyName();
  }

  Future<void> _refreshFacultyName() async {
    final maLop = selectedClass.value;
    if (maLop.isEmpty) {
      facultyNameOfClass.value = '';
      return;
    }
    try {
      final doc = await _firestore.collection('classes').doc(maLop).get();
      final facultyId = (doc.data()?['facultyId'] ?? '').toString().trim();
      facultyNameOfClass.value = facultyId.isEmpty
          ? ''
          : await OrgService.facultyNameOfId(facultyId);
    } catch (_) {
      facultyNameOfClass.value = '';
    }
  }

  Future<void> fetchYearsForCourse() async {
    if (selectedCourse.value.isEmpty) return;

    final query =
        await _firestore
            .collection('courses')
            .where('name', isEqualTo: selectedCourse.value)
            .get();

    if (query.docs.isNotEmpty) {
      final year = query.docs.first['year'];
      years.value = _parseYearRange(year);
    } else {
      years.clear();
    }
  }

  List<String> _parseYearRange(String yearString) {
    final match = RegExp(r'Year (\d+)').firstMatch(yearString);
    if (match != null) {
      final maxYear = int.parse(match.group(1)!);
      return List.generate(maxYear, (i) => 'Year ${i + 1}');
    }
    return [];
  }

  void togglePasswordVisibility() =>
      obscurePassword.value = !obscurePassword.value;
  void toggleConfirmPasswordVisibility() =>
      obscureConfirmPassword.value = !obscureConfirmPassword.value;

  void _showLoading() {
    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );
  }

  void _hideLoading() {
    if (Get.isDialogOpen ?? false) Get.back();
  }

  Future<void> submitForm() async {
    if (!formKey.currentState!.validate()) return;

    final regNo = registrationNumber.text.trim();
    final emailText = email.text.trim();

    _showLoading();

    try {
      final schoolId = selectedSchoolId.value;

      final existing =
          await _firestore
              .collection('students')
              .where('registrationNumber', isEqualTo: regNo)
              .get();

      final emailExists =
          await _firestore
              .collection('students')
              .where('email', isEqualTo: emailText)
              .get();

      if (existing.docs.any(
        (doc) => OrgService.schoolIdOf(doc.data()) == schoolId,
      )) {
        _hideLoading();
        showAlert('errorTitle'.tr, 'errRegNoExists'.tr, Colors.red);
        return;
      }

      if (emailExists.docs.isNotEmpty) {
        _hideLoading();
        showAlert('errorTitle'.tr, 'errEmailExists'.tr, Colors.red);
        return;
      }

      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: emailText,
        password: password.text.trim(),
      );

      // The class code determines the faculty of the student account.
      var facultyId = '';
      try {
        final classFaculties = await OrgService.classFacultyMap(
          schoolId: schoolId,
        );
        facultyId = classFaculties[selectedClass.value] ?? '';
      } catch (error) {
        debugPrint('Class faculty lookup skipped: $error');
      }

      final student = StudentModel(
        registrationNumber: regNo,
        name: name.text.trim(),
        email: emailText,
        course: selectedCourse.value,
        year: selectedYear.value,
        maLop: selectedClass.value,
        schoolId: schoolId,
        facultyId: facultyId,
        role: UserScope.roleStudent,
      );

      await _firestore
          .collection('students')
          .doc(userCredential.user!.uid)
          .set(student.toMap());

      final box = GetStorage();
      box.write('role', 'student');
      if (!kIsWeb) {
        NotificationService.initialize().catchError((error) {
          debugPrint('Notification setup skipped: $error');
        });
      }

      _hideLoading();
      showAlert(
        'successTitle'.tr,
        'msgSignedUpAs'.trArgs([student.name]),
        Colors.green,
      );

      Get.offAllNamed('/StudentNavigation');
    } on FirebaseAuthException catch (e) {
      _hideLoading();
      showAlert(
        'authErrorTitle'.tr,
        e.message ?? 'errSomethingWrong'.tr,
        Colors.red,
      );
    } catch (e) {
      _hideLoading();
      showAlert(
        'errorTitle'.tr,
        'errSignupFailed'.trArgs(['$e']),
        Colors.red,
      );
    }
  }

  @override
  void onClose() {
    _schoolsSub?.cancel();
    _classesSub?.cancel();
    _catalogueSub?.cancel();
    _schoolWorker?.dispose();
    _classWorker?.dispose();
    registrationNumber.dispose();
    name.dispose();
    email.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.onClose();
  }
}

class ScheduleSessionLite {
  final String maLop;
  final String schoolId;

  const ScheduleSessionLite({required this.maLop, required this.schoolId});
}
