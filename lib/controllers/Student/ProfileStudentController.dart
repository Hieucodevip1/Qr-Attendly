import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/StudentProfile.dart';

import '../../services/NotificationServices.dart';

class ProfileStudentController extends GetxController {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  var isEditing = false.obs;
  var isLoading = true.obs;
  var showDeleteConfirm = false.obs;

  final picker = ImagePicker();

  final nameController = TextEditingController();
  final emailController = TextEditingController();

  var student = Rxn<StudentModel>(); // Nullable because it loads async

  @override
  void onInit() {
    super.onInit();
    fetchStudentData();
  }

  void toggleEdit() => isEditing.value = !isEditing.value;

  void updateName(String name) {
    nameController.text = name;
    student.update((s) => s?.copyWith(name: name));
  }

  void updateEmail(String email) {
    emailController.text = email;
    student.update((s) => s?.copyWith(email: email));
  }

  Future<void> pickImage() async {
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      // Update local path only (hardcoded)
      student.update((s) => s?.copyWith(profileImagePath: picked.path));

      // Show snackbar to inform user syncing is not implemented yet
      Get.snackbar(
        'noteTitle'.tr,
        'msgProfilePhotoLocal'.tr,
        backgroundColor: Colors.orange,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> fetchStudentData() async {
    isLoading.value = true;

    try {
      final user = _auth.currentUser;
      if (user == null) {
        Get.snackbar('errorTitle'.tr, 'errNoUserLoggedIn'.tr);
        return;
      }

      final doc = await _firestore.collection('students').doc(user.uid).get();
      if (!doc.exists) {
        Get.snackbar('errorTitle'.tr, 'errDataNotFound'.tr);
        return;
      }

      student.value = StudentModel.fromMap(doc.data()!);

      nameController.text = student.value?.name ?? '';
      emailController.text = student.value?.email ?? '';
    } catch (e) {
      Get.snackbar(
        'errorTitle'.tr,
        'errLoadData'.trArgs(['$e']),
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> saveProfileChanges() async {
    final user = _auth.currentUser;
    if (user == null) return;

    final updatedStudent = student.value?.copyWith(
      name: nameController.text,
      email: student.value?.email,
    );

    if (updatedStudent != null) {
      try {
        await _firestore
            .collection('students')
            .doc(user.uid)
            .update({
              'name': updatedStudent.name,
              if (updatedStudent.profileImagePath != null)
                'profileImagePath': updatedStudent.profileImagePath,
            });
        student.value = updatedStudent;
        isEditing.value = false;

        Get.snackbar(
          'successTitle'.tr,
          'msgProfileUpdated'.tr,
          backgroundColor: Colors.green,
          colorText: Colors.white,
        );
      } catch (e) {
        Get.snackbar(
          'errorTitle'.tr,
          'errFailedSave'.trArgs(['$e']),
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    }
  }

  void loadingDialog() {
    Get.dialog(Center(child: CircularProgressIndicator()));
  }

  void _hideDialog() {
    if (Get.isDialogOpen ?? false) {
      Get.back();
    }
  }

  Future<void> handleDeleteAccount() async {
    loadingDialog();
    try {
      final user = _auth.currentUser;
      if (user == null) throw 'errNoUserLoggedIn'.tr;

      await NotificationService.clearTokenOnSignOut();
      await _firestore.collection('students').doc(user.uid).delete();
      await user.delete();
      _hideDialog();

      Get.snackbar(
        'msgAccountDeleted'.tr,
        'msgStudentDeleted'.tr,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      Get.offAllNamed('/AccountType');
    } catch (e) {
      _hideDialog();
      Get.snackbar(
        'errorTitle'.tr,
        'errFailedDelete'.trArgs(['$e']),
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    }
  }
}
