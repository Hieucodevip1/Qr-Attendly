import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/services/OrgService.dart';
import '../../utils/showAlert.dart'; // Adjust the import path if needed

class SigninStudentController extends GetxController {
  final TextEditingController regNoController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final RxBool obscureText = true.obs;

  var schools = <SchoolInfo>[].obs;
  var selectedSchoolId = UserScope.defaultSchoolId.obs;
  var selectedSchoolName = ''.obs;
  var previewScope = Rxn<UserScope>();
  var previewMismatch = false.obs;
  var idInput = ''.obs;

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GetStorage _box = GetStorage();

  StreamSubscription<List<SchoolInfo>>? _schoolsSub;
  Worker? _idWorker;
  Worker? _schoolWorker;

  String get contextSchoolName => selectedSchoolName.value.isNotEmpty
      ? selectedSchoolName.value
      : selectedSchoolId.value;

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

    _idWorker = debounce(idInput, (_) => _preview(), time: const Duration(milliseconds: 350));
    _schoolWorker = ever(selectedSchoolId, (_) => _preview());
  }

  void onIdChanged(String value) => idInput.value = value.trim();

  void selectSchoolById(String? id) {
    if (id == null) return;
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

  void togglePasswordVisibility() {
    obscureText.value = !obscureText.value;
  }

  Future<void> _preview() async {
    final regNo = idInput.value.trim();
    if (regNo.isEmpty) {
      previewScope.value = null;
      previewMismatch.value = false;
      return;
    }
    try {
      final query = await _firestore
          .collection('students')
          .where('registrationNumber', isEqualTo: regNo)
          .get();
      if (query.docs.isEmpty) {
        previewScope.value = null;
        previewMismatch.value = false;
        return;
      }
      final schoolId = selectedSchoolId.value;
      final match = query.docs.where(
        (d) => OrgService.schoolIdOf(d.data()) == schoolId,
      );
      if (match.isEmpty) {
        previewScope.value = null;
        previewMismatch.value = true;
        return;
      }
      previewMismatch.value = false;
      previewScope.value = await OrgService.scopeFromAccountDoc(
        match.first.data(),
        fallbackRole: UserScope.roleStudent,
      );
    } catch (_) {
      previewScope.value = null;
      previewMismatch.value = false;
    }
  }

  void _showLoading() {
    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );
  }

  void _hideLoading() {
    if (Get.isDialogOpen ?? false) Get.back();
  }

  Future<void> login() async {
    final regNo = regNoController.text.trim();
    final password = passwordController.text.trim();

    if (regNo.isEmpty || password.isEmpty) {
      showAlert('errorTitle'.tr, 'errFillAllFields'.tr, Colors.red);
      return;
    }

    _showLoading();

    try {
      final query =
          await _firestore
              .collection('students')
              .where('registrationNumber', isEqualTo: regNo)
              .get();

      if (query.docs.isEmpty) {
        _hideLoading();
        showAlert(
          'errorTitle'.tr,
          'errNoStudentFound'.tr,
          Colors.red,
        );
        return;
      }

      final schoolId = selectedSchoolId.value;
      final match = query.docs.where(
        (d) => OrgService.schoolIdOf(d.data()) == schoolId,
      );
      if (match.isEmpty) {
        _hideLoading();
        showAlert(
          'errorTitle'.tr,
          'errAccountDifferentSchool'.trArgs([contextSchoolName]),
          Colors.red,
        );
        return;
      }

      if (match.length != 1) {
        throw FirebaseAuthException(code: 'invalid-credential');
      }
      final doc = match.single;
      final email = doc.data()['email'] as String;
      final credential = await _auth.signInWithEmailAndPassword(
        email: email, password: password,
      );
      UserScope scope;
      try {
        final uid = credential.user?.uid ?? '';
        final profile = await _firestore.collection('students').doc(uid)
            .get(const GetOptions(source: Source.server));
        final data = profile.data();
        if (data == null || !UserScope.matchesLogin(
          authenticatedUid: uid,
          profileUid: doc.id,
          schoolId: schoolId,
          accountCode: regNo,
          lecturer: false,
          profile: data,
        )) {
          throw FirebaseAuthException(code: 'invalid-credential');
        }
        scope = await OrgService.scopeFromAccountDoc(
          data, fallbackRole: UserScope.roleStudent,
        );
      } catch (_) {
        await _auth.signOut();
        await _box.remove('role');
        await _box.remove('schoolId');
        rethrow;
      }

      _box.write('role', 'student');
      _box.write('schoolId', scope.schoolId);
      if (!kIsWeb) {
        NotificationService.initialize().catchError((error) {
          debugPrint('Notification setup skipped: $error');
        });
      }

      _hideLoading();
      showAlert('successTitle'.tr, 'msgLoginSuccess'.tr, Colors.green);

      Future.delayed(const Duration(milliseconds: 600), () {
        Get.offAllNamed('/StudentNavigation');
      });
    } on FirebaseAuthException catch (e) {
      _hideLoading();
      showAlert(
        'errLoginFailed'.tr,
        e.message ?? 'errAuthFailed'.tr,
        Colors.red,
      );
    } catch (e) {
      _hideLoading();
      showAlert(
        'errorTitle'.tr,
        'errUnexpected'.trArgs(['$e']),
        Colors.red,
      );
    }
  }

  Future<void> forgotPassword() async {
    final regNo = regNoController.text.trim();

    if (regNo.isEmpty) {
      showAlert(
        'errorTitle'.tr,
        'errEnterRegNoFirst'.tr,
        Colors.orange,
      );
      return;
    }

    _showLoading();

    try {
      final query =
          await _firestore
              .collection('students')
              .where('registrationNumber', isEqualTo: regNo)
              .get();

      final schoolId = selectedSchoolId.value;
      final match = query.docs.where(
        (d) => OrgService.schoolIdOf(d.data()) == schoolId,
      );
      if (match.isEmpty) {
        _hideLoading();
        showAlert(
          'errorTitle'.tr,
          'errNoStudentFound'.tr,
          Colors.red,
        );
        return;
      }

      final email = match.first.data()['email'];

      await _auth.sendPasswordResetEmail(email: email);

      _hideLoading();
      showAlert(
        'msgPasswordReset'.tr,
        'msgResetLinkSent'.trArgs(['$email']),
        Colors.green,
      );
    } catch (e) {
      _hideLoading();
      showAlert(
        'errorTitle'.tr,
        'errResetFailed'.trArgs(['$e']),
        Colors.red,
      );
    }
  }

  @override
  void onClose() {
    _schoolsSub?.cancel();
    _idWorker?.dispose();
    _schoolWorker?.dispose();
    regNoController.dispose();
    passwordController.dispose();
    super.onClose();
  }
}
