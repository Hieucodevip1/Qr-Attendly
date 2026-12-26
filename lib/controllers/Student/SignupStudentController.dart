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

  var isLoading = false.obs;
  var obscurePassword = true.obs;
  var obscureConfirmPassword = true.obs;

  StreamSubscription<List<SchoolInfo>>? _schoolsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _classesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _catalogueSub;
  Worker? _schoolWorker;
  Worker? _classWorker;
  Worker? _courseWorker;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _coursesSub;
  List<Map<String, dynamic>> _courseCatalogue = [];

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
    _courseWorker = ever(selectedCourse, (_) {
      selectedYear.value = ''; // Clear selected year
      fetchYearsForCourse(); // Reload year list
    });

    _schoolWorker = ever(selectedSchoolId, (_) {
      selectedCourse.value = '';
      selectedYear.value = '';
      years.clear();
      _rebuildCourses();
      selectedClass.value = '';
      facultyNameOfClass.value = '';
      _rebuildClasses();
    });
    _classWorker = ever(selectedClass, (_) => _refreshFacultyName());
  }

  void selectSchoolById(String? id) {
    for (final school in schools) {
      if (school.id == id) {
        selectedSchoolName.value = school.name;
        selectedSchoolId.value = school.id;
        return;
      }
    }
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
    _coursesSub?.cancel();
    _coursesSub = _firestore.collection('courses').snapshots().listen((snapshot) {
      _courseCatalogue = snapshot.docs.map((doc) => doc.data()).toList();
      _rebuildCourses();
      fetchYearsForCourse();
    }, onError: (_) {});
  }

  void _rebuildCourses() {
    final schoolId = selectedSchoolId.value;
    final names = _courseCatalogue
        .where((data) => OrgService.schoolIdOf(data) == schoolId)
        .map((data) => (data['name'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty).toSet().toList()..sort();
    courses.assignAll(names);
    if (!names.contains(selectedCourse.value)) selectedCourse.value = '';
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
      final school = selectedSchoolId.value;
      final matches = _catalogue.where((item) =>
          item.schoolId == school && item.maLop == maLop);
      final facultyId = matches.isEmpty ? '' : matches.first.facultyId;
      final facultyName = facultyId.isEmpty ? '' : await OrgService.facultyNameOfId(facultyId);
      if (selectedSchoolId.value == school && selectedClass.value == maLop) {
        facultyNameOfClass.value = facultyName;
      }
    } catch (_) {
      facultyNameOfClass.value = '';
    }
  }

  Future<void> fetchYearsForCourse() async {
    final matches = _courseCatalogue.where((data) =>
        OrgService.schoolIdOf(data) == selectedSchoolId.value &&
        data['name'] == selectedCourse.value);
    years.assignAll(matches.isEmpty ? <String>[] :
        _parseYearRange((matches.first['year'] ?? '').toString()));
    if (!years.contains(selectedYear.value)) selectedYear.value = '';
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
    if (isLoading.value || formKey.currentState?.validate() != true) return;
    isLoading.value = true;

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
      box.write('schoolId', schoolId);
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
    } finally {
      isLoading.value = false;
    }
  }

  @override
  void onClose() {
    _schoolsSub?.cancel();
    _classesSub?.cancel();
    _catalogueSub?.cancel();
    _schoolWorker?.dispose();
    _courseWorker?.dispose();
    _coursesSub?.cancel();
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
