import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:qr_attendly/config/android_device_demo.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/services/GoogleAccountService.dart';
import 'package:qr_attendly/services/LegacyAccountService.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

/// Design Studio V2 "Đăng nhập cá nhân": email/password and Google sign-in
/// for independent personal accounts (no school required).
class AccountSignIn extends StatefulWidget {
  final Future<UserCredential> Function(String email, String password)? emailSignIn;
  final Future<void> Function()? cleanupFailedSignIn;
  const AccountSignIn({super.key, this.emailSignIn, this.cleanupFailedSignIn});
  @override
  State<AccountSignIn> createState() => _AccountSignInState();
}

class _AccountSignInState extends State<AccountSignIn> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _feedbackKey;
  bool _feedbackSuccess = false;

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    if (arguments is PasswordChangedNotice) {
      _feedbackKey = 'authPasswordChangedSignIn';
      _feedbackSuccess = true;
    } else if (arguments is AccountCreatedNotice) {
      _feedbackKey = 'authSignUpDone';
      _feedbackSuccess = true;
    } else if (arguments is String && arguments.trim().contains('@')) {
      _email.text = arguments.trim();
    }
  }

  void _clearFeedback() {
    if (mounted && _feedbackKey != null) setState(() => _feedbackKey = null);
  }

  void _feedback(String key, {bool success = false}) {
    if (mounted) setState(() { _feedbackKey = key; _feedbackSuccess = success; });
  }

  void _authFailure(String code) =>
      _feedback(authFailureMessageKey(code, localDemo: RestApiConfig.localDemo));

  bool get _validEmail => StagingConfig.enabled
      ? StagingConfig.fixtureEmail(_email.text.trim()) : _email.text.trim().contains('@');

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
    if (_busy) return;
    _clearFeedback();
    if (_form.currentState?.validate() != true) return;
    final email = _email.text.trim(), password = _password.text;
    await _authenticate(() => widget.emailSignIn?.call(email, password) ??
        FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password));
  }

  Future<void> _authenticate(Future<UserCredential> Function() signIn) async {
    if (_busy) return;
    setState(() { _busy = true; _feedbackKey = null; });
    var completed = false;
    try {
      // Invoke the provider from the button gesture before awaiting storage.
      // This avoids unnecessarily losing the browser popup's user activation.
      final credential = await signIn();
      await _clearLocalSession();
      if (!mounted) return;
      if (credential.user == null) { _feedback('authEmailLoginFailed'); return; }
      if (StagingConfig.enabled) {
        final user = credential.user!;
        final token = await user.getIdTokenResult(true);
        if (!StagingConfig.isTester(user.uid, user.email ?? '',
            user.emailVerified, token.claims?['qr_staging_tester'])) {
          _feedback('authEmailLoginFailed');
          return;
        }
        if (!mounted) return;
      }
      if (AccountV2.enabled) {
        completed = true;
        Get.offAllNamed('/AccountWorkspace', arguments: const WorkspaceEntryIntent.personal());
        return;
      }
      final access = await LegacyAccountService.resolveCurrentUser();
      if (access == null || !mounted) {
        if (mounted) _feedback('authProfileUnavailable');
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
    } on FirebaseAuthException catch (error) {
      if (!GoogleAccountService.cancelled(error.code)) _authFailure(error.code);
    } on FirebaseException catch (error) {
      _authFailure(error.code);
    } catch (_) {
      _feedback('authEmailLoginFailed');
    } finally {
      if (!completed) {
        if (widget.cleanupFailedSignIn != null) {
          try { await widget.cleanupFailedSignIn!(); } catch (_) {}
        } else {
          try { await FirebaseAuth.instance.signOut(); } catch (_) {}
          try { await _clearLocalSession(); } catch (_) {}
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openRecover() {
    if (_busy) return;
    Get.toNamed('/RecoverPassword', arguments: _email.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final showGoogle = !StagingConfig.enabled;
    final googleEnabled = !AndroidDeviceDemo.requested && GoogleAccountService.supported;
    return PopScope(
      canPop: !_busy,
      child: AuthShell(
        v2Entry: true,
        child: Form(
          key: _form,
          child: AutofillGroup(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(alignment: Alignment.centerLeft, child: AuthBrandMark(size: 37)),
              const SizedBox(height: 12),
              Text('personalLoginTitle'.tr, style: TextStyle(
                color: p.ink, fontSize: 25, height: 1.2,
                fontWeight: FontWeight.w800, letterSpacing: -.8)),
              const SizedBox(height: 8),
              Text('personalLoginSubtitle'.tr, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
              if (StagingConfig.enabled)
                Padding(padding: const EdgeInsets.only(top: 8),
                  child: Text('STAGING — synthetic test accounts only',
                    style: TextStyle(color: p.accent, fontWeight: FontWeight.bold, fontSize: 12))),
              const SizedBox(height: 22),
              AuthTextField(
                controller: _email, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'email'.tr, hint: 'emailHint'.tr,
                keyboard: TextInputType.emailAddress,
                autofill: const [AutofillHints.email],
                validate: (_) => _validEmail ? null : 'authInvalidEmail'.tr),
              const SizedBox(height: 14),
              AuthPasswordField(
                controller: _password, enabled: !_busy, onChanged: (_) => _clearFeedback(),
                label: 'password'.tr, hint: 'passwordHint'.tr,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) { if (!_busy) _login(); }),
              if (!StagingConfig.enabled)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('personal-forgot-password'),
                    onPressed: _busy ? null : _openRecover,
                    style: TextButton.styleFrom(
                      foregroundColor: p.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text('forgotPassword'.tr, style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                ),
              if (_feedbackKey != null) ...[
                const SizedBox(height: 6),
                AuthInlineFeedback(key: const Key('account-sign-in-feedback'),
                  message: _feedbackKey!.tr, success: _feedbackSuccess, onDismiss: _clearFeedback),
                const SizedBox(height: 10),
              ] else
                const SizedBox(height: 4),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('account-sign-in-submit'),
                onPressed: _busy ? null : _login,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                child: _busy
                    ? const SizedBox(height: 20, width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('signIn'.tr, style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14))),
              if (showGoogle) ...[
                AuthSeparator(text: 'personalLoginOr'.tr),
                OutlinedButton.icon(
                  key: const Key('account-sign-in-google'),
                  onPressed: _busy || !googleEnabled ? null : () => _authenticate(GoogleAccountService.signIn),
                  icon: const Icon(Icons.public_rounded, size: 20),
                  label: Text('authContinueGoogle'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.ink,
                    backgroundColor: p.panel,
                    minimumSize: const Size.fromHeight(46),
                    side: BorderSide(color: p.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                ),
                if (!googleEnabled) Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(Get.locale?.languageCode == 'vi' ? 'Google chưa khả dụng trong chế độ thử nghiệm này.' : 'Google sign-in is unavailable in this test configuration.',
                    textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 11)),
                ),
              ],
              AuthFooterPrompt(
                prompt: 'personalLoginNoAccount'.tr,
                action: 'personalLoginRegisterLink'.tr,
                actionKey: const Key('personal-to-register'),
                onPressed: _busy ? null : () => Get.toNamed('/AccountSignUp'),
              ),
            ],
          )),
        ),
      ),
    );
  }
}
