import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';

class AuthSignInPage extends StatelessWidget {
  final bool lecturer;
  final List<SchoolInfo> schools;
  final String selectedSchoolId;
  final ValueChanged<String?> onSchoolChanged;
  final TextEditingController accountController;
  final TextEditingController passwordController;
  final bool obscure;
  final VoidCallback onTogglePassword;
  final VoidCallback onSignIn;
  final VoidCallback onForgotPassword;
  final VoidCallback onSignUp;
  final String? feedback;
  final bool busy;
  final VoidCallback? onInputEdited;
  const AuthSignInPage({
    super.key, required this.lecturer, required this.schools,
    required this.selectedSchoolId, required this.onSchoolChanged,
    required this.accountController, required this.passwordController,
    required this.obscure, required this.onTogglePassword,
    required this.onSignIn, required this.onForgotPassword, required this.onSignUp,
    this.feedback, this.busy = false, this.onInputEdited,
  });

  InputDecoration _decoration(AuthPalette p, String label, IconData icon,
      {Widget? suffix}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: p.muted),
      prefixIcon: Icon(icon, color: p.muted, size: 21),
      suffixIcon: suffix,
      filled: true,
      fillColor: p.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
      border: border(p.border), enabledBorder: border(p.border),
      focusedBorder: border(p.accent),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return PopScope(canPop: !busy, child: AuthEntryShell(backEnabled:!busy,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: p.accentSoft, borderRadius: BorderRadius.circular(10),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(lecturer ? Icons.co_present_rounded : Icons.school_rounded,
                    color: p.accent, size: 18),
                  const SizedBox(width: 7),
                  Text((lecturer ? 'lecturer' : 'student').tr,
                    style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Text((lecturer ? 'lectureSignIn' : 'studentSignIn').tr,
              style: TextStyle(color: p.ink, fontSize: 27,
                fontWeight: FontWeight.w800, letterSpacing: -.55, height: 1.18)),
            const SizedBox(height: 10),
            Text('authSignInHint'.tr,
              style: TextStyle(color: p.muted, fontSize: 14, height: 1.45)),
            const SizedBox(height: 27),
            IgnorePointer(ignoring: busy, child: AuthSchoolField(schools: schools, selectedId: selectedSchoolId,
              onChanged: (id) { if (!busy) { onInputEdited?.call(); onSchoolChanged(id); } })),
            const SizedBox(height: 16),
            TextField(
              controller: accountController,
              enabled: !busy,
              onChanged: (_) => onInputEdited?.call(),
              style: TextStyle(color: p.ink),
              cursorColor: p.accent,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              decoration: _decoration(p,
                (lecturer ? 'lectureId' : 'registrationNumber').tr,
                Icons.badge_outlined),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: passwordController,
              enabled: !busy,
              onChanged: (_) => onInputEdited?.call(),
              style: TextStyle(color: p.ink),
              cursorColor: p.accent,
              obscureText: obscure,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) { if (!busy) onSignIn(); },
              decoration: _decoration(p, 'password'.tr, Icons.lock_outline_rounded,
                suffix: IconButton(
                  tooltip: (obscure ? 'authShowPassword' : 'authHidePassword').tr,
                  onPressed: busy ? null : onTogglePassword,
                  icon: Icon(obscure ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined, color: p.muted, size: 20),
                )),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: busy ? null : onForgotPassword,
                style: TextButton.styleFrom(foregroundColor: p.accent),
                child: Text('forgotPassword'.tr)),
            ),
            if (feedback != null) ...[
              AuthInlineFeedback(key: const Key('legacy-sign-in-feedback'), message: feedback!),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy ? null : onSignIn,
              style: FilledButton.styleFrom(
                backgroundColor: p.button, foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
              child: busy ? const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)) : Text('signIn'.tr,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('dontHaveAccount'.tr, style: TextStyle(color: p.muted)),
                TextButton(
                  onPressed: busy ? null : AccountV2.enabled ? () => Get.toNamed('/AccountSignUp') : onSignUp,
                  style: TextButton.styleFrom(foregroundColor: p.accent),
                  child: Text('signUpHere'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ],
        ),
      ),
    ));
  }
}
