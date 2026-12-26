import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/SignupStudentController.dart';
import 'package:qr_attendly/utils/SearchableDropdown.dart';
import 'package:qr_attendly/views/shared/OrgScopeBar.dart';

class SignupStudent extends StatelessWidget {
  SignupStudent({super.key});
  final SignupStudentController controller = Get.put(SignupStudentController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Form(
            key: controller.formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'studentSignUp'.tr,
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Obx(
                  () => OrgScopeBar(
                    schoolId: controller.selectedSchoolId.value,
                    facultyName: controller.contextFacultyName,
                    leadingText: 'registeringFor'.tr,
                  ),
                ),

                const SizedBox(height: 30),
                Text(
                  'academicInformation'.tr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.blue,
                  ),
                ),
                const SizedBox(height: 15),

                _sectionCard([
                  Obx(
                    () => _schoolDropdown(
                      controller.schools.map((s) => s.name).toList(),
                      controller.selectedSchoolName.value,
                      controller.selectSchoolByName,
                      context,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _inputField(
                    controller.registrationNumber,
                    'registrationNumber'.tr,
                    Icons.school_rounded,
                    (v) => v!.isEmpty ? 'required'.tr : null,
                    context,
                  ),
                  const SizedBox(height: 16),

                  SearchableDropdown(
                    items: controller.courses,
                    label: 'course'.tr,
                    selected: controller.selectedCourse,
                    validator:
                        (value) =>
                            value == null || value.isEmpty
                                ? 'pleaseSelectCourse'.tr
                                : null,
                  ),

                  const SizedBox(height: 16),

                  _dropdown(
                    controller.years,
                    'year'.tr,
                    controller.selectedYear,
                    context,
                  ),

                  const SizedBox(height: 16),

                  _dropdown(
                    controller.classes,
                    'classLabel'.tr,
                    controller.selectedClass,
                    context,
                  ),
                ], context),

                const SizedBox(height: 30),
                Text(
                  'personalInformation'.tr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.blue,
                  ),
                ),
                const SizedBox(height: 15),

                _sectionCard([
                  _inputField(
                    controller.name,
                    'fullName'.tr,
                    Icons.person,
                    (v) => v!.isEmpty ? 'required'.tr : null,
                    context,
                  ),
                  const SizedBox(height: 16),
                  _inputField(
                    controller.email,
                    'email'.tr,
                    Icons.email,
                    (v) => v!.isEmpty ? 'required'.tr : null,
                    context,
                  ),
                  const SizedBox(height: 16),
                  Obx(
                    () => _passwordField(
                      controller.password,
                      'password'.tr,
                      controller.obscurePassword.value,
                      controller.togglePasswordVisibility,
                      context,
                    ),
                  ),
                ], context),

                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: controller.submitForm,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'signUp'.tr,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Center(
                  child: TextButton(
                    onPressed: () => Get.back(),
                    child: Text.rich(
                      TextSpan(
                        text: 'alreadyHaveAccount'.tr,
                        style: const TextStyle(color: Colors.black87),
                        children: [
                          TextSpan(
                            text: 'signInHere'.tr,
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
    );
  }

  Widget _schoolDropdown(
    List<String> items,
    String selected,
    void Function(String?) onChanged,
    BuildContext context,
  ) {
    final theme = Theme.of(context).colorScheme;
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
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Colors.blue),
        ),
        prefixIcon: const Padding(
          padding: EdgeInsets.only(right: 12),
          child: Icon(Icons.account_balance_rounded, color: Colors.grey),
        ),
        filled: true,
        fillColor: theme.onSecondaryFixedVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      validator: (value) =>
          value == null || value.isEmpty ? 'pleaseSelectSchool'.tr : null,
    );
  }

  Widget _sectionCard(List<Widget> children, BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.onSecondary,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _inputField(
    TextEditingController controller,
    String label,
    IconData icon,
    String? Function(String?) validator,
    BuildContext context,
  ) {
    return TextFormField(
      cursorColor: Colors.blue,
      controller: controller,
      validator: validator,

      decoration: InputDecoration(
        prefixIcon: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Icon(icon, color: Colors.grey[600]),
        ),

        labelText: label,
        labelStyle: TextStyle(color: Colors.blue),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.blue),
        ),
        filled: true,
        fillColor: Theme.of(context).colorScheme.onSecondaryFixedVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
    );
  }

  Widget _dropdown(
    List<String> items,
    String hint,
    RxString selected,
    BuildContext context,
  ) {
    return Obx(
      () => DropdownButtonFormField<String>(
        isExpanded: true, // This ensures the dropdown takes all available width
        value: selected.value.isEmpty ? null : selected.value,
        items:
            items
                .map(
                  (item) => DropdownMenuItem(
                    value: item,
                    child: Text(item, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
        onChanged: (value) => selected.value = value ?? '',
        decoration: InputDecoration(
          labelText: hint,
          labelStyle: TextStyle(color: Colors.blue),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.grey[300]!),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.grey[300]!),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.blue),
          ),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Icon(Icons.arrow_drop_down, color: Colors.grey),
          ),
          filled: true,
          fillColor: Theme.of(context).colorScheme.onSecondaryFixedVariant,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
        validator:
            (value) =>
                value == null || value.isEmpty
                    ? 'pleaseSelectHint'.trArgs([hint])
                    : null,
      ),
    );
  }

  Widget _passwordField(
    TextEditingController controller,
    String label,
    bool isObscured,
    VoidCallback toggle,
    BuildContext context,
  ) {
    return TextFormField(
      cursorColor: Colors.blue,
      controller: controller,
      obscureText: isObscured,
      validator: (value) => value!.isEmpty ? 'required'.tr : null,
      decoration: InputDecoration(
        prefixIcon: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Icon(Icons.lock, color: Colors.grey[600]),
        ),

        labelText: label,
        labelStyle: TextStyle(color: Colors.blue),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.blue),
        ),
        filled: true,
        fillColor: Theme.of(context).colorScheme.onSecondaryFixedVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            isObscured ? Icons.visibility : Icons.visibility_off,
            color: Colors.grey[600],
          ),
          onPressed: toggle,
        ),
      ),
    );
  }
}
