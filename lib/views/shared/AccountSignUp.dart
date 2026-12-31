import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

/// Design Studio V2 "Tạo tài khoản": creates a personal Firebase identity
/// (name, email, password). No school profile or permission is granted.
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
  bool _busy = false;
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
      final displayName = _name.text.trim();
      try {
        await user.updateDisplayName(displayName);
      } catch (_) {
        // The identity is still usable; the workspace lets the user set a name.
      }
      if (!mounted) return;
      if (AccountV2.enabled) {
        // Verification is sent from the workspace. This keeps a failed email
        // delivery from being mistaken for a failed account creation.
        Get.offAllNamed('/AccountWorkspace', arguments: const WorkspaceEntryIntent.personal());
        return;
      }
      // Without the account-v2 workspace there is no membership screen yet;
      // return to personal sign-in with a confirmation instead of a dead end.
      try { await FirebaseAuth.instance.signOut(); } catch (_) {}
      if (!mounted) return;
      Get.offAllNamed('/AccountSignIn', arguments: const AccountCreatedNotice());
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
    return PopScope(
      canPop: !_busy,
      child: AuthShell(
        child: Form(
          key: _form,
          child: AutofillGroup(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(alignment: Alignment.centerLeft, child: AuthBrandMark(size: 48)),
              const SizedBox(height: 12),
              Text('registerTitle'.tr, style: TextStyle(color: p.ink, fontSize: 25,
                height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -.8)),
              const SizedBox(height: 8),
              Text('registerSubtitle'.tr, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
              const SizedBox(height: 22),
              AuthTextField(
                controller: _name, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'fullName'.tr, hint: 'registerNameHint'.tr,
                autofill: const [AutofillHints.name]),
              const SizedBox(height: 14),
              AuthTextField(
                controller: _email, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'email'.tr, hint: 'emailHint'.tr,
                keyboard: TextInputType.emailAddress,
                autofill: const [AutofillHints.email],
                validate: (value) => value.contains('@') ? null : 'authInvalidEmail'.tr),
              const SizedBox(height: 14),
              AuthPasswordField(
                controller: _password, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'password'.tr, hint: 'passwordHint'.tr, isNew: true,
                validate: (value) => value.length >= 6 ? null : 'authPasswordLength'.tr),
              const SizedBox(height: 14),
              AuthPasswordField(
                controller: _confirmation, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'authConfirmPassword'.tr, hint: 'registerConfirmHint'.tr, isNew: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) { if (!_busy) _register(); },
                validate: (value) => value == _password.text ? null : 'authPasswordMismatch'.tr),
              if (_feedbackKey != null) ...[
                const SizedBox(height: 14),
                AuthInlineFeedback(key: const Key('account-sign-up-feedback'),
                  message: _feedbackKey!.tr, onDismiss: _clearFeedback),
              ],
              const SizedBox(height: 22),
              FilledButton(
                key: const Key('account-sign-up-submit'),
                onPressed: _busy ? null : _register,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                child: _busy
                    ? const SizedBox(width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('createAccount'.tr, style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              AuthFooterPrompt(
                prompt: 'registerHasAccount'.tr,
                action: 'signIn'.tr,
                actionKey: const Key('register-to-sign-in'),
                onPressed: _busy ? null : () => Get.offNamed('/AccountSignIn'),
              ),
            ],
          )),
        ),
      ),
    );
  }
}
