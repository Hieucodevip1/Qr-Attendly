import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/SigninStudentController.dart';
import 'package:qr_attendly/views/shared/AuthSignInPage.dart';

class SigninStudent extends StatelessWidget {
  final SigninStudentController controller = Get.put(SigninStudentController());

  SigninStudent({super.key});

  @override
  Widget build(BuildContext context) => Obx(() => AuthSignInPage(
    lecturer: false,
    schools: controller.schools.toList(),
    selectedSchoolId: controller.selectedSchoolId.value,
    onSchoolChanged: controller.selectSchoolById,
    accountController: controller.regNoController,
    passwordController: controller.passwordController,
    obscure: controller.obscureText.value,
    onTogglePassword: controller.togglePasswordVisibility,
    onSignIn: controller.login,
    feedback: controller.loginFeedback.value,
    busy: controller.signingIn.value,
    onInputEdited: controller.clearLoginFeedback,
    onForgotPassword: controller.forgotPassword,
    onSignUp: () => Get.toNamed('/Signup_student'),
  ));
}
