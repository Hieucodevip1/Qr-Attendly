import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/services/OrgService.dart';
import '../../utils/showAlert.dart'; // Make sure this points to your showAlert file

class SigninLectureController extends GetxController {
  final TextEditingController lectureIdController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final RxBool obscureText = true.obs;
  final RxBool signingIn = false.obs;
  final RxnString loginFeedback = RxnString();
  void clearLoginFeedback() { loginFeedback.value = null; }

  var schools = <SchoolInfo>[].obs;
  var selectedSchoolId = UserScope.defaultSchoolId.obs;
  var selectedSchoolName = ''.obs;
  var previewScope = Rxn<UserScope>();
  var previewMismatch = false.obs;
  var idInput = ''.obs;

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final box = GetStorage();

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

  /// Live lookup so the user sees which school/faculty the account belongs to
  /// before pressing "Sign in".
  Future<void> _preview() async {
    final id = idInput.value.trim();
    if (id.isEmpty) {
      previewScope.value = null;
      previewMismatch.value = false;
      return;
    }
    try {
      final query = await _firestore
          .collection('lectures')
          .where('lectureId', isEqualTo: id)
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
        fallbackRole: UserScope.roleLecturer,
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
    if (signingIn.value) return;
    clearLoginFeedback();
    final lectureId = lectureIdController.text.trim();
    final password = passwordController.text;

    if (lectureId.isEmpty || password.isEmpty) {
      loginFeedback.value = 'errFillAllFields'.tr;
      return;
    }

    signingIn.value = true;

    try {
      final query =
          await _firestore
              .collection('lectures')
              .where('lectureId', isEqualTo: lectureId)
              .get();

      if (query.docs.isEmpty) {
        loginFeedback.value = 'errLectureIdNotFound'.tr;
        return;
      }

      final schoolId = selectedSchoolId.value;
      final match = query.docs.where(
        (d) => OrgService.schoolIdOf(d.data()) == schoolId,
      );
      if (match.isEmpty) {
        loginFeedback.value = 'errAccountDifferentSchool'.trArgs([contextSchoolName]);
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
        final profile = await _firestore.collection('lectures').doc(uid)
            .get(const GetOptions(source: Source.server));
        final data = profile.data();
        if (data == null || !UserScope.matchesLogin(
          authenticatedUid: uid,
          profileUid: doc.id,
          schoolId: schoolId,
          accountCode: lectureId,
          lecturer: true,
          profile: data,
        )) {
          throw FirebaseAuthException(code: 'invalid-credential');
        }
        scope = await OrgService.scopeFromAccountDoc(
          data, fallbackRole: UserScope.roleLecturer,
        );
      } catch (_) {
        await _auth.signOut();
        await box.remove('role');
        await box.remove('schoolId');
        rethrow;
      }

      box.write('role', 'lecture');
      box.write('schoolId', scope.schoolId);
      //notification listener
      if (!kIsWeb) {
        NotificationService.initialize().catchError((error) {
          debugPrint('Notification setup skipped: $error');
        });
      }

      Get.offAllNamed('/LectureNavigation');
    } on FirebaseException catch (e) {
      loginFeedback.value = authFailureMessageKey(e.code, localDemo: RestApiConfig.localDemo).tr;
    } catch (_) {
      loginFeedback.value = 'authEmailLoginFailed'.tr;
    } finally {
      signingIn.value = false;
    }
  }

  Future<void> resetPassword() async {
    final lectureId = lectureIdController.text.trim();

    if (lectureId.isEmpty) {
      showAlert(
        'inputRequired'.tr,
        'msgEnterLectureId'.tr,
        Colors.orange,
      );
      return;
    }

    try {
      final query =
          await _firestore
              .collection('lectures')
              .where('lectureId', isEqualTo: lectureId)
              .get();

      final schoolId = selectedSchoolId.value;
      final match = query.docs.where(
        (d) => OrgService.schoolIdOf(d.data()) == schoolId,
      );
      if (match.isEmpty) {
        showAlert(
          'errorTitle'.tr,
          'errLectureIdNotFound'.tr,
          Colors.red,
        );
        return;
      }

      final email = match.first.data()['email'];

      await _auth.sendPasswordResetEmail(email: email);
      showAlert(
        'msgPasswordReset'.tr,
        'msgCheckEmailReset'.tr,
        Colors.green,
      );
    } catch (e) {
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
    lectureIdController.dispose();
    passwordController.dispose();
    super.onClose();
  }
}
