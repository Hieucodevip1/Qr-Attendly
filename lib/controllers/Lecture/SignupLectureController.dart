import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import '../../models/SignupLectureModel.dart';
import '../../models/UserScope.dart';
import '../../services/NotificationServices.dart';
import '../../services/OrgService.dart';
import '../../utils/showAlert.dart';

class SignupLectureController extends GetxController {
  final formKey = GlobalKey<FormState>();

  final name = TextEditingController();
  final email = TextEditingController();
  final lectureId = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  var schools = <SchoolInfo>[].obs;
  var selectedSchoolId = UserScope.defaultSchoolId.obs;
  var selectedSchoolName = ''.obs;

  var selectedDepartment = ''.obs;
  var departments = <String>[].obs;
  var facultyNames = <String>[].obs;

  var obscurePassword = true.obs;
  var obscureConfirmPassword = true.obs;
  var isLoading = false.obs;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final box = GetStorage();

  StreamSubscription<List<SchoolInfo>>? _schoolsSub;
  StreamSubscription<List<FacultyInfo>>? _facultiesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _departmentsSub;
  Worker? _schoolWorker;

  List<FacultyInfo> _faculties = [];
  List<String> _legacyDepartments = [];

  void _rebuildDepartments() {
    final merged = <String>{...facultyNames, ..._legacyDepartments}.toList()
      ..sort();
    departments.assignAll(merged);
  }

  String get contextSchoolName => selectedSchoolName.value.isNotEmpty
      ? selectedSchoolName.value
      : selectedSchoolId.value;

  String get contextFacultyName => selectedDepartment.value;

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

    _schoolWorker = ever(selectedSchoolId, (_) {
      selectedDepartment.value = '';
      _listenOrgCatalogue();
    });
    _listenOrgCatalogue();
  }

  void _listenOrgCatalogue() {
    final schoolId = selectedSchoolId.value;
    _facultiesSub?.cancel();
    _faculties = [];
    _legacyDepartments = [];
    facultyNames.clear();
    departments.clear();
    _facultiesSub = OrgService.watchFaculties(schoolId: schoolId).listen((list) {
      if (selectedSchoolId.value != schoolId) return;
      _faculties = list;
      facultyNames.assignAll(list.map((f) => f.name));
      _rebuildDepartments();
    }, onError: (_) {});

    _departmentsSub?.cancel();
    _departmentsSub = _firestore.collection('departments').snapshots().listen(
      (snapshot) {
        if (selectedSchoolId.value != schoolId) return;
        _legacyDepartments = snapshot.docs
            .where((doc) => OrgService.schoolIdOf(doc.data()) == schoolId)
            .map((doc) => doc.data()['name'])
            .whereType<String>()
            .toList();
        _rebuildDepartments();
      },
      onError: (error) {
        debugPrint('Failed to load departments: $error');
      },
    );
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

  void selectSchoolByName(String? name) {
    if (name == null || name.isEmpty) return;
    for (final s in schools) {
      if (s.name == name) {
        selectedSchoolName.value = s.name;
        selectedSchoolId.value = s.id;
        return;
      }
    }
  }

  /// Creates a new department from the signup form and selects it.
  Future<void> addDepartment(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) return;

    String? existing;
    for (final item in departments) {
      if (item.toLowerCase() == name.toLowerCase()) {
        existing = item;
        break;
      }
    }
    if (existing != null) {
      selectedDepartment.value = existing;
      return;
    }

    try {
      await _firestore.collection('departments').add({
        'name': name,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': 'lecturer_signup',
        'schoolId': selectedSchoolId.value,
      });
      departments.add(name);
      selectedDepartment.value = name;
    } catch (error) {
      debugPrint('Failed to add department: $error');
      showAlert(
        'errorTitle'.tr,
        'errAddDepartment'.trArgs(['$error']),
        Colors.red,
      );
    }
  }

  void togglePasswordVisibility() =>
      obscurePassword.value = !obscurePassword.value;

  void toggleConfirmPasswordVisibility() =>
      obscureConfirmPassword.value = !obscureConfirmPassword.value;

  void showLoadingDialog() {
    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );
  }

  Future<void> submitForm() async {
    if (isLoading.value || formKey.currentState?.validate() != true) return;

    final id = lectureId.text.trim();
    final mail = email.text.trim();

    try {
      isLoading.value = true;
      showLoadingDialog(); // Show loading spinner

      final schoolId = selectedSchoolId.value;

      // Check if lecture ID already exists in this school
      final idCheck =
          await _firestore
              .collection('lectures')
              .where('lectureId', isEqualTo: id)
              .get();

      if (idCheck.docs.any(
        (doc) => OrgService.schoolIdOf(doc.data()) == schoolId,
      )) {
        if (Get.isDialogOpen ?? false) Get.back(); // Close loading dialog
        showAlert('errorTitle'.tr, 'errLectureIdExists'.tr, Colors.red);
        return;
      }

      // Check if email already used
      final emailCheck =
          await _firestore
              .collection('lectures')
              .where('email', isEqualTo: mail)
              .get();

      if (emailCheck.docs.isNotEmpty) {
        if (Get.isDialogOpen ?? false) Get.back(); // Close loading dialog
        showAlert(
          'errorTitle'.tr,
          'errEmailUsed'.tr,
          Colors.red,
        );
        return;
      }

      // Create Firebase Auth user
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: mail,
        password: password.text.trim(),
      );

      // Resolve the faculty of the selected school from the catalogue.
      var facultyId =
          OrgService.facultyIdForDepartment(
            selectedDepartment.value,
            _faculties,
          ) ??
          '';
      var facultyName = OrgService.facultyNameOf(facultyId, _faculties);

      final lecture = LectureModel(
        name: name.text.trim(),
        email: mail,
        lectureId: id,
        department: selectedDepartment.value,
        schoolId: schoolId,
        facultyId: facultyId,
        role: UserScope.roleLecturer,
        facultyName: facultyName,
      );

      await _firestore
          .collection('lectures')
          .doc(userCredential.user!.uid)
          .set(lecture.toMap());

      // Save role locally
      box.write('role', 'lecture');
      box.write('schoolId', schoolId);

      // Close the spinner before doing any notification setup. On web the
      // local-notifications/FCM plugins can block indefinitely, so don't await it.
      if (Get.isDialogOpen ?? false) Get.back();
      if (!kIsWeb) {
        NotificationService.initialize().catchError((error) {
          debugPrint('Notification setup skipped: $error');
        });
      }

      showAlert(
        'successTitle'.tr,
        'msgSignedUpAs'.trArgs([lecture.name]),
        Colors.green,
      );

      Get.offAllNamed('/LectureNavigation');
    } on FirebaseAuthException catch (e) {
      if (Get.isDialogOpen ?? false) Get.back(); // Close loading dialog
      showAlert(
        'errorTitle'.tr,
        e.message ?? 'errAuthFailed'.tr,
        Colors.red,
      );
    } catch (e) {
      if (Get.isDialogOpen ?? false) Get.back(); // Close loading dialog
      showAlert(
        'errorTitle'.tr,
        'errUnexpected'.trArgs(['$e']),
        Colors.red,
      );
    } finally {
      isLoading.value = false;
    }
  }

  @override
  void onClose() {
    _schoolsSub?.cancel();
    _facultiesSub?.cancel();
    _departmentsSub?.cancel();
    _schoolWorker?.dispose();
    name.dispose();
    email.dispose();
    lectureId.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.onClose();
  }
}
