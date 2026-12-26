import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/SignupStudentController.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

class SignupStudent extends StatelessWidget {
  SignupStudent({super.key});
  final SignupStudentController controller = Get.put(SignupStudentController());

  @override
  Widget build(BuildContext context) => Obx(() => AuthSignupForm(
    lecturer: false, formKey: controller.formKey,
    schools: controller.schools.toList(), schoolId: controller.selectedSchoolId.value,
    onSchoolChanged: controller.selectSchoolById,
    academicFields: [
      AuthTextField(controller: controller.registrationNumber, label: 'registrationNumber'.tr, icon: Icons.badge_outlined),
      AuthChoiceField(label: 'course'.tr, icon: Icons.menu_book_outlined,
        options: {for (final value in controller.courses) value: value},
        selected: controller.selectedCourse.value,
        changed: (value) => controller.selectedCourse.value = value ?? ''),
      AuthChoiceField(label: 'year'.tr, icon: Icons.calendar_today_outlined,
        options: {for (final value in controller.years) value: value},
        selected: controller.selectedYear.value,
        changed: (value) => controller.selectedYear.value = value ?? ''),
      AuthChoiceField(label: 'classLabel'.tr, icon: Icons.groups_outlined,
        options: {for (final value in controller.classes) value: value},
        selected: controller.selectedClass.value,
        changed: (value) => controller.selectedClass.value = value ?? ''),
    ],
    name: controller.name, email: controller.email, password: controller.password,
    confirmation: controller.confirmPassword,
    obscure: controller.obscurePassword.value, obscureConfirmation: controller.obscureConfirmPassword.value,
    togglePassword: controller.togglePasswordVisibility,
    toggleConfirmation: controller.toggleConfirmPasswordVisibility,
    busy: controller.isLoading.value, submit: controller.submitForm,
  ));
}
