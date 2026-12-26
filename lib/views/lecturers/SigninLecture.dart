import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/SigninLectureController.dart';
import 'package:qr_attendly/views/shared/AuthSignInPage.dart';

class SigninLecture extends StatelessWidget {
  final SigninLectureController controller = Get.put(SigninLectureController());

  SigninLecture({super.key});

  @override
  Widget build(BuildContext context) => Obx(() => AuthSignInPage(
    lecturer: true,
    schools: controller.schools.toList(),
    selectedSchoolId: controller.selectedSchoolId.value,
    onSchoolChanged: controller.selectSchoolById,
    accountController: controller.lectureIdController,
    passwordController: controller.passwordController,
    obscure: controller.obscureText.value,
    onTogglePassword: controller.togglePasswordVisibility,
    onSignIn: controller.login,
    feedback: controller.loginFeedback.value,
    busy: controller.signingIn.value,
    onInputEdited: controller.clearLoginFeedback,
    onForgotPassword: controller.resetPassword,
    onSignUp: () => Get.toNamed('/Signup_lecture'),
  ));
}
