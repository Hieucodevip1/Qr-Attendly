import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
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
    return PopScope(canPop: !_busy, child: AuthShell(
      child: Form(key: _form, child: AutofillGroup(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('createAccount'.tr, style: TextStyle(color: p.ink,
            fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -.5)),
          const SizedBox(height: 8),
          Text('authV2SignUpHint'.tr, style: TextStyle(color: p.muted, height: 1.45)),
          const SizedBox(height: 24),
          AuthTextField(controller: _email, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'email'.tr,
            icon: Icons.email_outlined, keyboard: TextInputType.emailAddress,
            autofill: const [AutofillHints.email],
            validate: (value) => value.contains('@') ? null : 'authInvalidEmail'.tr),
          const SizedBox(height: 14),
          AuthTextField(controller: _password, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'password'.tr,
            icon: Icons.lock_outline, obscure: _obscure,
            toggle: () => setState(() => _obscure = !_obscure),
            autofill: const [AutofillHints.newPassword],
            validate: (value) => value.length >= 6 ? null : 'authPasswordLength'.tr),
          const SizedBox(height: 14),
          AuthTextField(controller: _confirmation, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'authConfirmPassword'.tr,
            icon: Icons.lock_outline, obscure: _obscureConfirmation,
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
              minimumSize: const Size.fromHeight(54)),
            child: _busy ? const SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)) : Text('createAccount'.tr),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: _busy ? null : () => Get.offNamed('/AccountSignIn'),
            style: TextButton.styleFrom(foregroundColor: p.accent), child: Text('signIn'.tr)),
        ],
      ))),
    ));
  }
}
