import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/SigninLectureController.dart';
import 'package:qr_attendly/views/shared/OrgScopeBar.dart';

class SigninLecture extends StatelessWidget {
  final SigninLectureController controller = Get.put(SigninLectureController());

  SigninLecture({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'lectureSignIn'.tr,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 24),
                  Obx(
                    () => _schoolDropdown(
                      controller.schools.map((s) => s.name).toList(),
                      controller.selectedSchoolName.value,
                      controller.selectSchoolByName,
                      context,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Obx(() {
                    final scope = controller.previewScope.value;
                    final mismatch = controller.previewMismatch.value;
                    if (mismatch) {
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.orange.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          'errAccountDifferentSchool'.trArgs([
                            controller.contextSchoolName,
                          ]),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.brown,
                          ),
                        ),
                      );
                    }
                    return OrgScopeBar(
                      schoolId:
                          scope?.schoolId ?? controller.selectedSchoolId.value,
                      facultyId: scope?.facultyId ?? '',
                      facultyName: scope?.facultyName ?? '',
                      roleKey: scope != null
                          ? (scope.role == 'lecturer'
                              ? 'roleLecturer'
                              : scope.roleLabelKey)
                          : null,
                      leadingText: scope != null
                          ? 'accountBelongsTo'.tr
                          : 'loginSchoolHint'.tr,
                    );
                  }),
                  const SizedBox(height: 24),
                  Text(
                    'authentication'.tr,
                    style: const TextStyle(
                      color: Colors.blue,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 15),
                  _styledInputField(
                    hintText: 'lectureId'.tr,
                    controller: controller.lectureIdController,
                    icon: Icons.badge,
                    onChanged: controller.onIdChanged,
                    context: context,
                  ),
                  const SizedBox(height: 20),
                  Obx(
                    () => _styledInputField(
                      hintText: 'password'.tr,
                      controller: controller.passwordController,
                      icon: Icons.vpn_key,
                      obscure: controller.obscureText.value,
                      suffixIcon: IconButton(
                        icon: Icon(
                          controller.obscureText.value
                              ? Icons.visibility
                              : Icons.visibility_off,
                          color: Colors.grey,
                        ),
                        onPressed: controller.togglePasswordVisibility,
                      ),
                      context: context,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        controller.resetPassword();
                      },
                      child: Text(
                        'forgotPassword'.tr,
                        style: const TextStyle(color: Colors.blue),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: controller.login,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'signIn'.tr,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: TextButton(
                      onPressed: () => Get.toNamed('/Signup_lecture'),
                      child: Text.rich(
                        TextSpan(
                          text: 'dontHaveAccount'.tr,
                          style: const TextStyle(color: Colors.black87),
                          children: [
                            TextSpan(
                              text: 'signUpHere'.tr,
                              style: const TextStyle(color: Colors.blue),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _schoolDropdown(
    List<String> items,
    String selected,
    void Function(String?) onChanged,
    BuildContext context,
  ) {
    return DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: selected.isEmpty ? null : selected,
      items:
          items
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(item, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: 'schoolLabel'.tr,
        labelStyle: const TextStyle(color: Colors.blue),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        prefixIcon: const Padding(
          padding: EdgeInsets.only(right: 12),
          child: Icon(Icons.account_balance_rounded, color: Colors.grey),
        ),
        filled: true,
        fillColor: Theme.of(context).colorScheme.onSecondary,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );
  }

  Widget _styledInputField({
    required String hintText,
    required TextEditingController controller,
    required IconData icon,
    bool obscure = false,
    Widget? suffixIcon,
    ValueChanged<String>? onChanged,
    required BuildContext context,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSecondary,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: TextField(
        cursorColor: Colors.blue,
        controller: controller,
        obscureText: obscure,
        onChanged: onChanged,
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: Colors.grey),
          suffixIcon: suffixIcon,
          hintText: hintText,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }
}
