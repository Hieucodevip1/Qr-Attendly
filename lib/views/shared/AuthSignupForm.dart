import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';

class AuthSignupForm extends StatelessWidget {
  final bool lecturer;
  final GlobalKey<FormState> formKey;
  final List<SchoolInfo> schools;
  final String schoolId;
  final ValueChanged<String?> onSchoolChanged;
  final List<Widget> academicFields;
  final TextEditingController name, email, password, confirmation;
  final bool obscure, obscureConfirmation, busy;
  final VoidCallback togglePassword, toggleConfirmation, submit;
  const AuthSignupForm({
    super.key, required this.lecturer, required this.formKey, required this.schools,
    required this.schoolId, required this.onSchoolChanged, required this.academicFields,
    required this.name, required this.email, required this.password, required this.confirmation,
    required this.obscure, required this.obscureConfirmation, required this.busy,
    required this.togglePassword, required this.toggleConfirmation, required this.submit,
  });

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthEntryShell(backEnabled:!busy,
      child: Form(
        key: formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text((lecturer ? 'lecturerSignUp' : 'studentSignUp').tr,
                style: TextStyle(color: p.ink, fontSize: 27,
                  fontWeight: FontWeight.w800, height: 1.18, letterSpacing: -.5)),
              const SizedBox(height: 8),
              Text('authSignupHint'.tr, style: TextStyle(color: p.muted, height: 1.4)),
              const SizedBox(height: 24),
              _section(p, Icons.account_balance_outlined, 'academicInformation'.tr),
              const SizedBox(height: 14),
              AuthSchoolField(schools: schools, selectedId: schoolId,
                onChanged: onSchoolChanged),
              if (schools.isEmpty) ...[
                const SizedBox(height: 8),
                Text('authNoSchools'.tr, style: TextStyle(color: p.muted, fontSize: 12)),
              ],
              for (final field in academicFields) ...[
                const SizedBox(height: 14), field,
              ],
              const SizedBox(height: 26),
              _section(p, Icons.person_outline_rounded, 'personalInformation'.tr),
              const SizedBox(height: 14),
              AuthTextField(controller: name,
                label: (lecturer ? 'lecturerName' : 'fullName').tr,
                icon: Icons.person_outline, autofill: const [AutofillHints.name]),
              const SizedBox(height: 14),
              AuthTextField(controller: email, label: 'email'.tr,
                icon: Icons.email_outlined, keyboard: TextInputType.emailAddress,
                autofill: const [AutofillHints.email],
                validate: (value) => value.contains('@') ? null : 'authInvalidEmail'.tr),
              const SizedBox(height: 14),
              AuthTextField(controller: password, label: 'password'.tr,
                icon: Icons.lock_outline_rounded, obscure: obscure,
                toggle: togglePassword, autofill: const [AutofillHints.newPassword],
                validate: (value) => value.length >= 6 ? null : 'authPasswordLength'.tr),
              const SizedBox(height: 14),
              AuthTextField(controller: confirmation, label: 'authConfirmPassword'.tr,
                icon: Icons.lock_outline_rounded, obscure: obscureConfirmation,
                toggle: toggleConfirmation,
                validate: (value) => value == password.text ? null : 'authPasswordMismatch'.tr),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy ? null : submit,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: busy
                    ? const SizedBox(width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('signUp'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 12),
              Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('alreadyHaveAccount'.tr, style: TextStyle(color: p.muted)),
                  TextButton(onPressed: () {
                    Get.offNamed(lecturer ? '/Signin_lecture' : '/Signin_student');
                  }, style: TextButton.styleFrom(foregroundColor: p.accent),
                    child: Text('signInHere'.tr)),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(AuthPalette p, IconData icon, String label) => Row(children: [
    Icon(icon, color: p.accent, size: 20), const SizedBox(width: 8),
    Expanded(child: Text(label,
      style: TextStyle(color: p.ink, fontWeight: FontWeight.w800, fontSize: 16))),
  ]);
}

InputDecoration authFieldDecoration(AuthPalette p, String label, IconData icon, {Widget? suffix, String? hint, String? helper, bool entryStyle=false}) {
  OutlineInputBorder border(Color color, {double width = 1}) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    labelText: entryStyle?null:label, hintText: hint, helperText: helper,
    helperMaxLines: 3, errorMaxLines: 3,
    labelStyle: TextStyle(color: p.muted),
    // The shared InputDecorationTheme provides focused/error floating labels.
    prefixIcon: entryStyle ? null : Icon(icon, color: p.muted, size: 20), suffixIcon: suffix,
    hintStyle: entryStyle ? TextStyle(color:p.muted.withValues(alpha:.75),fontSize:13) : null,
    isDense: entryStyle,
    constraints: entryStyle ? const BoxConstraints(minHeight:43) : null,
    suffixIconConstraints: entryStyle ? const BoxConstraints(minWidth:40,minHeight:40) : null,
    filled: true, fillColor: entryStyle?p.panel:p.field,
    contentPadding: EdgeInsets.symmetric(horizontal: entryStyle ? 11 : 14, vertical: entryStyle ? 12 : 16),
    border: border(entryStyle?p.border:p.muted), enabledBorder: border(entryStyle?p.border:p.muted), focusedBorder: border(p.accent, width: 2),
    disabledBorder: border(p.border),
  );
}

class AuthTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint, helper;
  final IconData icon;
  final bool obscure;
  final VoidCallback? toggle;
  final TextInputType? keyboard;
  final List<String>? autofill;
  final String? Function(String)? validate;
  final ValueChanged<String>? onChanged;
  final bool enabled, v2Label;
  const AuthTextField({
    super.key, required this.controller, required this.label, required this.icon,
    this.obscure = false, this.toggle, this.keyboard, this.autofill, this.validate, this.onChanged, this.enabled = true, this.hint, this.helper, this.v2Label=false,
  });
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final entry=AuthEntryShell.active(context)||v2Label;
    final field=TextFormField(
      controller: controller, enabled: enabled, onChanged: onChanged, style: TextStyle(color: enabled ? p.ink : p.muted,fontSize:entry ? 13 : null),
      cursorColor: p.accent, keyboardType: keyboard,
      obscureText: obscure, autocorrect: toggle == null,
      enableSuggestions: toggle == null, autofillHints: autofill,
      smartDashesType: toggle == null ? null : SmartDashesType.disabled,
      smartQuotesType: toggle == null ? null : SmartQuotesType.disabled,
      textInputAction: TextInputAction.next,
      validator: (value) {
        if (value == null || value.trim().isEmpty) return 'required'.tr;
        return validate?.call(value);
      },
      decoration: authFieldDecoration(p, label, icon, hint: hint, helper: helper, entryStyle:entry,
        suffix: toggle == null ? null : IconButton(
          onPressed: enabled ? toggle : null, tooltip: (obscure ? 'authShowPassword' : 'authHidePassword').tr,
          icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            color: p.muted, size: 20),
        )),
    );
    if(!entry)return field;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ExcludeSemantics(child:Text(label,style:TextStyle(color:p.ink,fontSize:12,fontWeight:FontWeight.w600))),
      const SizedBox(height:7),
      Semantics(label:label,child:field),
    ]);
  }
}

class AuthChoiceField extends StatelessWidget {
  final String label, selected;
  final IconData icon;
  final Map<String, String> options;
  final ValueChanged<String?> changed;
  const AuthChoiceField({
    super.key, required this.label, required this.selected,
    required this.icon, required this.options, required this.changed,
  });
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final value = options.containsKey(selected) ? selected : null;
    return DropdownButtonFormField<String>(
      key: ValueKey('$label:$value:${options.length}'),
      initialValue: value, isExpanded: true, dropdownColor: p.panel,
      style: TextStyle(color: p.ink, fontSize: 15),
      decoration: authFieldDecoration(p, label, icon),
      items: options.entries.map((item) => DropdownMenuItem(
        value: item.key, child: Text(item.value, overflow: TextOverflow.ellipsis),
      )).toList(),
      onChanged: options.isEmpty ? null : changed,
      validator: (value) => value == null || value.isEmpty ? 'pleaseSelectHint'.trArgs([label]) : null,
    );
  }
}

/// A new/current/confirmation password field with independent visibility.
class AuthPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helper, hint;
  final bool enabled, isNew, v2Label;
  final String? Function(String)? validate;
  final ValueChanged<String>? onChanged;

  const AuthPasswordField({super.key, required this.controller, required this.label,
    this.enabled = true, this.isNew = false, this.helper, this.hint, this.validate, this.onChanged, this.v2Label=false});

  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _obscure = true;
  @override
  Widget build(BuildContext context) => AuthTextField(
    controller: widget.controller, label: widget.label, icon: Icons.lock_outline,v2Label:widget.v2Label,
    helper: widget.helper, hint:widget.hint, enabled: widget.enabled, obscure: _obscure,
    autofill: widget.isNew ? const [AutofillHints.newPassword] : const [AutofillHints.password],
    validate: widget.validate, onChanged: widget.onChanged,
    toggle: () => setState(() => _obscure = !_obscure),
  );
}
