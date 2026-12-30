import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:qr_attendly/config/android_device_demo.dart';
import 'package:qr_attendly/views/shared/PhoneAccountRecovery.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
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
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

/// Common email entry point for existing profiles during the membership
/// migration. Legacy identifier sign-in and signup remain available.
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
  bool _obscure = true;
  String? _feedbackKey;
  bool _feedbackSuccess = false;

  @override
  void initState() {
    super.initState();
    if (Get.arguments is PasswordChangedNotice) {
      _feedbackKey = 'authPasswordChangedSignIn';
      _feedbackSuccess = true;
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

  Future<void> _reset() async {
    if (_busy) return;
    _clearFeedback();
    if (!_validEmail) {
      _feedback('authInvalidEmail');
      return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email.text.trim());
      _feedback('authResetIfExists', success: true);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        _feedback('authResetIfExists', success: true);
      } else {
        _authFailure(e.code);
      }
    } catch (_) {
      _feedback('authEmailLoginFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return PopScope(
      canPop: !_busy,
      child: AuthEntryShell(
        backEnabled: !_busy,
        title: AccountV2.enabled?profileText('Đăng nhập cá nhân','Personal sign-in'):'signIn'.tr,
        subtitle:(AccountV2.enabled ? 'authV2SignInHint' : 'authEmailSignInHint').tr,
        child: Form(
          key: _form,
          child: AutofillGroup(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (StagingConfig.enabled)
                Padding(padding: const EdgeInsets.only(top: 8),
                  child: Text('STAGING — synthetic test accounts only',
                    style: TextStyle(color: p.accent, fontWeight: FontWeight.bold))),
              AuthTextField(controller: _email, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'email'.tr,
                icon: Icons.email_outlined,
                keyboard: TextInputType.emailAddress,
                autofill: const [AutofillHints.email],
                validate: (_) => _validEmail ? null : 'authInvalidEmail'.tr),
              const SizedBox(height: 14),
              AuthTextField(controller: _password, enabled: !_busy, onChanged: (_) => _clearFeedback(), label: 'password'.tr,
                icon: Icons.lock_outline_rounded, obscure: _obscure,
                autofill: const [AutofillHints.password],
                toggle: () => setState(() => _obscure = !_obscure)),
              if (!StagingConfig.enabled) Align(alignment: Alignment.centerRight,
                child: TextButton(onPressed: _busy ? null : _reset,
                  style: TextButton.styleFrom(foregroundColor: p.accent),
                  child: Text('forgotPassword'.tr))),
              if (_feedbackKey != null) ...[
                AuthInlineFeedback(key: const Key('account-sign-in-feedback'),
                  message: _feedbackKey!.tr, success: _feedbackSuccess, onDismiss: _clearFeedback),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 8),
              FilledButton(key: const Key('account-sign-in-submit'), onPressed: _busy ? null : _login,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                child: _busy
                    ? const SizedBox(height: 20, width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('signIn'.tr, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (!StagingConfig.enabled && !AndroidDeviceDemo.requested && AccountV2.enabled && GoogleAccountService.supported) ...[
                const SizedBox(height: 14),
                Row(children:[Expanded(child:Divider(color:p.border)),Padding(
                  padding:const EdgeInsets.symmetric(horizontal:10),
                  child:Text(profileText('hoặc','or'),style:TextStyle(color:p.muted,fontSize:12))),
                  Expanded(child:Divider(color:p.border))]),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _authenticate(GoogleAccountService.signIn),
                  icon: const Icon(Icons.account_circle_outlined),
                  label: Text('authContinueGoogle'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.ink, minimumSize: const Size.fromHeight(52),
                    side: BorderSide(color: p.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                ),
              ],
              if(!StagingConfig.enabled&&AccountV2.enabled&&RestApiConfig.configured)...[
                const SizedBox(height:8),
                OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const SchoolAccountSignIn())),
                  icon:const Icon(Icons.school_outlined),label:Text(profileText('Đăng nhập tài khoản trường','School account sign-in'))),
                TextButton(onPressed:_busy?null:()async{
                  final recovered=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>const PhoneAccountRecovery()));
                  if(recovered==true&&mounted)_feedback('authResetSuccess',success:true);
                },child:Text(profileText('Khôi phục qua số điện thoại','Recover via phone'))),
              ],
              const SizedBox(height: 12),
              if (!AccountV2.strict) OutlinedButton.icon(
                key: const Key('legacy-account-sign-in'),
                onPressed: _busy ? null : () => Get.toNamed('/Role', arguments: {'mode': 'Sign In'}),
                icon: const Icon(Icons.badge_outlined),
                label: Text('authLegacySignIn'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.accent, minimumSize: const Size.fromHeight(48),
                  side: BorderSide(color: p.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
              ),
              const SizedBox(height: 8),
              if (!StagingConfig.enabled) Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,children:[
                Text(profileText('Chưa có tài khoản?','New here?'),style:TextStyle(color:p.muted)),
                TextButton(
                onPressed: _busy ? null : () {
                  if (AccountV2.enabled) {
                    Get.toNamed('/AccountSignUp');
                  } else {
                    Get.toNamed('/Role', arguments: {'mode': 'Sign Up'});
                  }
                },
                style: TextButton.styleFrom(foregroundColor: p.accent),
                child: Text('createAccount'.tr),
              )]),
            ],
          )),
        ),
      ),
    );
  }
}
