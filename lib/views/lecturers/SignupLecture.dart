import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/SignupLectureController.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

class SignupLecture extends StatelessWidget {
  SignupLecture({super.key});
  final SignupLectureController controller = Get.put(SignupLectureController());

  @override
  Widget build(BuildContext context) => Obx(() => AuthSignupForm(
    lecturer: true, formKey: controller.formKey,
    schools: controller.schools.toList(), schoolId: controller.selectedSchoolId.value,
    onSchoolChanged: controller.selectSchoolById,
    academicFields: [
      AuthTextField(controller: controller.lectureId, label: 'lectureId'.tr, icon: Icons.badge_outlined),
      AuthChoiceField(label: 'department'.tr, icon: Icons.apartment_outlined,
        options: {for (final value in controller.departments) value: value},
        selected: controller.selectedDepartment.value,
        changed: (value) => controller.selectedDepartment.value = value ?? ''),
    ],
    name: controller.name, email: controller.email, password: controller.password,
    confirmation: controller.confirmPassword,
    obscure: controller.obscurePassword.value, obscureConfirmation: controller.obscureConfirmPassword.value,
    togglePassword: controller.togglePasswordVisibility,
    toggleConfirmation: controller.toggleConfirmPasswordVisibility,
    busy: controller.isLoading.value, submit: controller.submitForm,
  ));
}
