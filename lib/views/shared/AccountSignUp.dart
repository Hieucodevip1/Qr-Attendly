import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

/// Creates a Firebase identity only; no school profile or permission is granted.
class AccountSignUp extends StatefulWidget {
  const AccountSignUp({super.key});
  @override
  State<AccountSignUp> createState() => _AccountSignUpState();
}

class _AccountSignUpState extends State<AccountSignUp> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false, _obscure = true, _obscureConfirmation = true;
  String? _feedbackKey;

  void _clearFeedback() {
    if (mounted && _feedbackKey != null) setState(() => _feedbackKey = null);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_busy || _form.currentState?.validate() != true) return;
    setState(() { _busy = true; _feedbackKey = null; });
    try {
      final box = GetStorage();
      await box.remove('role');
      await box.remove('schoolId');
      if (Get.isRegistered<UserSessionController>()) {
        Get.find<UserSessionController>().clearSession();
      }
      final result = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(), password: _password.text,
      );
      final user = result.user;
      if (user == null) throw StateError('No authenticated account.');
      if(AccountV2.enabled&&_name.text.trim().isNotEmpty){
        try{await user.updateDisplayName(_name.text.trim());}catch(_){
          // Account creation has already succeeded; the personal profile
          // remains editable in the authenticated workspace.
        }
      }
      if (!mounted) return;
      // Verification is sent from the workspace. This keeps a failed email
      // delivery from being mistaken for a failed account creation.
      Get.offAllNamed('/AccountWorkspace', arguments: const WorkspaceEntryIntent.personal());
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _feedbackKey =
        error.code == 'email-already-in-use' ? 'authEmailRegisteredHint' :
        error.code == 'weak-password' ? 'authNewPasswordRejected' :
        authFailureMessageKey(error.code) == 'authEmailLoginFailed' ? 'authV2SignUpFailed' :
        authFailureMessageKey(error.code));
    } catch (_) {
      if (mounted) setState(() => _feedbackKey = 'authV2SignUpFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return PopScope(canPop: !_busy, child: AuthEntryShell(
      backEnabled:!_busy,title:'createAccount'.tr,subtitle:AccountV2.enabled?profileText('Bắt đầu quản lý việc học và giảng dạy.','Start managing learning and teaching.'):'authV2SignUpHint'.tr,
      child: Form(key: _form, child: AutofillGroup(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if(AccountV2.enabled)...[
            AuthTextField(controller:_name,enabled:!_busy,onChanged:(_)=>_clearFeedback(),label:'fullName'.tr,
              icon:Icons.person_outline,hint:profileText('Nhập họ và tên','Enter full name'),
              autofill:const [AutofillHints.name],keyboard:TextInputType.name,
              validate:(value)=>value.trim().length>100?profileText('Tối đa 100 ký tự','At most 100 characters'):null),
            const SizedBox(height:13),
          ],
          AuthTextField(controller: _email, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'email'.tr,
            icon: Icons.email_outlined,hint:'email@example.com', keyboard: TextInputType.emailAddress,
            autofill: const [AutofillHints.email],
            validate: (value) => value.contains('@') ? null : 'authInvalidEmail'.tr),
          const SizedBox(height: 14),
          AuthTextField(controller: _password, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'password'.tr,
            icon: Icons.lock_outline, obscure: _obscure,hint:profileText('Nhập mật khẩu','Enter password'),
            toggle: () => setState(() => _obscure = !_obscure),
            autofill: const [AutofillHints.newPassword],
            validate: (value) => value.length >= 6 ? null : 'authPasswordLength'.tr),
          const SizedBox(height: 14),
          AuthTextField(controller: _confirmation, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'authConfirmPassword'.tr,
            icon: Icons.lock_outline, obscure: _obscureConfirmation,hint:profileText('Nhập lại mật khẩu','Re-enter password'),
            toggle: () => setState(() => _obscureConfirmation = !_obscureConfirmation),
            validate: (value) => value == _password.text ? null : 'authPasswordMismatch'.tr),
          if (_feedbackKey != null) ...[
            const SizedBox(height: 12),
            AuthInlineFeedback(message: _feedbackKey!.tr, onDismiss: _clearFeedback),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _register,
            style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46)),
            child: _busy ? const SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)) : Text('createAccount'.tr),
          ),
          const SizedBox(height: 12),
          Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,children:[
            Text('alreadyHaveAccount'.tr,style:TextStyle(color:p.muted,fontSize:12)),
            TextButton(onPressed: _busy ? null : () => Get.offNamed('/AccountSignIn'),
              style: TextButton.styleFrom(foregroundColor: p.accent), child: Text('signIn'.tr)),
          ]),
        ],
      ))),
    ));
  }
}
