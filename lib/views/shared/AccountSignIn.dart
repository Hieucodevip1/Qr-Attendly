import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/services/LegacyAccountService.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

/// Common email entry point for existing profiles during the membership
/// migration. Legacy identifier sign-in and signup remain available.
class AccountSignIn extends StatefulWidget {
  const AccountSignIn({super.key});
  @override
  State<AccountSignIn> createState() => _AccountSignInState();
}

class _AccountSignInState extends State<AccountSignIn> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;

  bool get _validEmail => _email.text.trim().contains('@');

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _clearLocalSession() async {
    final box = GetStorage();
    await box.remove('role');
    await box.remove('schoolId');
    if (Get.isRegistered<UserSessionController>()) {
      Get.find<UserSessionController>().clearSession();
    }
  }

  Future<void> _login() async {
    if (_busy || _form.currentState?.validate() != true) return;
    setState(() => _busy = true);
    var completed = false;
    var authStarted = false;
    try {
      await _clearLocalSession();
      final auth = FirebaseAuth.instance;
      authStarted = true;
      await auth.signInWithEmailAndPassword(
        email: _email.text.trim(), password: _password.text,
      );
      final access = await LegacyAccountService.resolveCurrentUser();
      if (access == null || !mounted) {
        if (mounted) showAlert('errorTitle'.tr, 'authProfileUnavailable'.tr, Colors.red);
        return;
      }
      final box = GetStorage();
      await box.write('role', access.storedRole);
      await box.write('schoolId', access.schoolId);
      if (Get.isRegistered<UserSessionController>()) {
        Get.find<UserSessionController>().setRole(
          access.lecturer ? UserRole.lecturer : UserRole.student);
      }
      if (!mounted) return;
      completed = true;
      if (!kIsWeb) {
        NotificationService.initialize().catchError((Object error) {
          debugPrint('Notification setup skipped: $error');
        });
      }
      Get.offAllNamed(access.lecturer ? '/LectureNavigation' : '/StudentNavigation');
    } catch (_) {
      if (mounted) showAlert('errLoginFailed'.tr, 'authEmailLoginFailed'.tr, Colors.red);
    } finally {
      if (!completed && authStarted) {
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {
          // The cached routing role has already been removed.
        }
        await _clearLocalSession();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_busy) return;
    if (!_validEmail) {
      showAlert('errorTitle'.tr, 'authInvalidEmail'.tr, Colors.orange);
      return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email.text.trim());
      if (mounted) showAlert('msgPasswordReset'.tr, 'authResetIfExists'.tr, Colors.green);
    } on FirebaseAuthException catch (e) {
      if (mounted) showAlert(
        e.code == 'user-not-found' ? 'msgPasswordReset'.tr : 'errorTitle'.tr,
        e.code == 'user-not-found' ? 'authResetIfExists'.tr : 'authEmailLoginFailed'.tr,
        e.code == 'user-not-found' ? Colors.green : Colors.red,
      );
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'authEmailLoginFailed'.tr, Colors.red);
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
              Text('signIn'.tr, style: TextStyle(
                color: p.ink, fontSize: 29, fontWeight: FontWeight.w800,
                letterSpacing: -.6)),
              const SizedBox(height: 8),
              Text('authEmailSignInHint'.tr, style: TextStyle(color: p.muted, height: 1.45)),
              const SizedBox(height: 24),
              AuthTextField(controller: _email, label: 'email'.tr,
                icon: Icons.email_outlined,
                keyboard: TextInputType.emailAddress,
                autofill: const [AutofillHints.email],
                validate: (_) => _validEmail ? null : 'authInvalidEmail'.tr),
              const SizedBox(height: 14),
              AuthTextField(controller: _password, label: 'password'.tr,
                icon: Icons.lock_outline_rounded, obscure: _obscure,
                autofill: const [AutofillHints.password],
                toggle: () => setState(() => _obscure = !_obscure)),
              Align(alignment: Alignment.centerRight,
                child: TextButton(onPressed: _busy ? null : _reset,
                  style: TextButton.styleFrom(foregroundColor: p.accent),
                  child: Text('forgotPassword'.tr))),
              const SizedBox(height: 8),
              FilledButton(onPressed: _busy ? null : _login,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                child: _busy
                    ? const SizedBox(height: 20, width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('signIn'.tr, style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(height: 18),
              Divider(color: p.border),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => Get.toNamed('/Role', arguments: {'mode': 'Sign In'}),
                icon: const Icon(Icons.badge_outlined),
                label: Text('authLegacySignIn'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.accent, minimumSize: const Size.fromHeight(48),
                  side: BorderSide(color: p.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : () => Get.toNamed('/Role', arguments: {'mode': 'Sign Up'}),
                style: TextButton.styleFrom(foregroundColor: p.accent),
                child: Text('createAccount'.tr),
              ),
            ],
          )),
        ),
      ),
    );
  }
}
