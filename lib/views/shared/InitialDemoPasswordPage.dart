import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart' show profileText;

/// Account-bound production adapter for the isolated initial-password flow.
class InitialDemoPasswordPage extends StatelessWidget {
  final String uid;
  final int minimumLength;
  final bool canDefer;
  final Widget? bottomNavigationBar;
  const InitialDemoPasswordPage({super.key, required this.uid,
    this.minimumLength = ordinaryPasswordMinimum,this.canDefer=false,this.bottomNavigationBar});

  Future<void> _change(String password, String? currentPassword) async {
    if (!RestApiConfig.localDemo) throw const QrApiException('PASSWORD_CHANGE_UNAVAILABLE');
    requireAttendanceAccount(uid);
    if (currentPassword != null) {
      final user = FirebaseAuth.instance.currentUser!;
      if (user.email == null || !user.providerData.any((p) => p.providerId == 'password')) {
        throw const QrApiException('PASSWORD_CHANGE_UNAVAILABLE');
      }
      final result = await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: currentPassword));
      requireAttendanceAccount(uid);
      if (result.user?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
      // Refresh auth_time, not merely the cached ID token.
      await user.getIdToken(true);
      requireAttendanceAccount(uid);
    }
    final client = attendanceClient(uid);
    try {
      final result = await client.changeInitialDemoPassword(password);
      requireAttendanceAccount(uid);
      if (result['changed'] != true) throw const QrApiException('PASSWORD_CHANGE_UNAVAILABLE');
    } finally { client.close(); }
  }

  Future<void> _returnToSignIn() async {
    final current = FirebaseAuth.instance.currentUser;
    if (current != null && current.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    if (current != null) await FirebaseAuth.instance.signOut();
    final box = GetStorage();
    await box.remove('role');
    await box.remove('schoolId');
    if (Get.isRegistered<UserSessionController>()) {
      Get.find<UserSessionController>().clearSession();
    }
    Get.offAllNamed('/AccountSignIn', arguments: const PasswordChangedNotice());
  }

  @override
  Widget build(BuildContext context) => InitialPasswordForm(
    minimum: demoInitialPasswordMinimum(minimumLength, localDemo: RestApiConfig.localDemo),
    change: _change, returnToSignIn: _returnToSignIn,
    requireCurrent:true,canDefer:canDefer,bottomNavigationBar:canDefer?bottomNavigationBar:null,
  );
}

/// Form/adapter separation keeps the RECENT_LOGIN_REQUIRED transition testable
/// without a real authentication provider or a stored password.
class InitialPasswordForm extends StatefulWidget {
  final int minimum;
  final bool requireCurrent,canDefer;
  final Widget? bottomNavigationBar;
  final Future<void> Function(String password, String? currentPassword) change;
  final Future<void> Function() returnToSignIn;
  const InitialPasswordForm({super.key, required this.minimum, required this.change,
    required this.returnToSignIn,this.requireCurrent=false,this.canDefer=false,this.bottomNavigationBar});
  @override
  State<InitialPasswordForm> createState() => _InitialPasswordFormState();
}

class _InitialPasswordFormState extends State<InitialPasswordForm> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController(), _confirm = TextEditingController(),
      _current = TextEditingController();
  bool _busy = false, _changed = false;
  late bool _needsReauth=widget.requireCurrent;
  String? _messageKey;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    _current.dispose();
    super.dispose();
  }

  String? _validate(String value) {
    if(_needsReauth&&_current.text.isNotEmpty&&value==_current.text)return 'authPasswordSame'.tr;
    final key = passwordValidationKey(value, minimum: widget.minimum, demoInitial: true);
    if (key == 'authPasswordPolicyLength') return 'authPasswordPolicyLength'.trArgs(['${widget.minimum}']);
    return key?.tr;
  }

  Future<void> _submit() async {
    if (_busy || _changed || _form.currentState?.validate() != true) return;
    setState(() { _busy = true; _messageKey = null; });
    try {
      await widget.change(_password.text, _needsReauth ? _current.text : null);
      if (!mounted) return;
      _password.clear(); _confirm.clear(); _current.clear();
      setState(() { _changed = true; _needsReauth = false; });
    } on QrApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'RECENT_LOGIN_REQUIRED') _needsReauth = true;
        _messageKey = passwordActionMessageKey(error.code, localDemo: RestApiConfig.localDemo);
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'requires-recent-login') _needsReauth = true;
        _messageKey = passwordActionMessageKey(error.code, localDemo: RestApiConfig.localDemo);
      });
    } catch (_) {
      if (mounted) setState(() => _messageKey = 'authPasswordChangeFailed');
    } finally {
      if (mounted) {
        _current.clear();
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _finish() async {
    if (_busy || !_changed) return;
    setState(() { _busy = true; _messageKey = null; });
    try { await widget.returnToSignIn(); }
    catch (_) {
      if (mounted) setState(() => _messageKey = 'authPasswordSignOutFailed');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !_changed,
    child: Scaffold(
      appBar: AppBar(title: Text(profileText('Đổi mật khẩu','Change password')), automaticallyImplyLeading: !_changed),
      bottomNavigationBar:_busy||_changed?null:widget.bottomNavigationBar,
      body: WorkspaceDetailList(maxWidth:620,children: [
        if (_changed) ...[
          AuthInlineFeedback(key: const Key('password-change-success'), success: true,
            message: 'authPasswordChangedSignIn'.tr),
          const SizedBox(height: 20),
          if (_messageKey != null) AuthInlineFeedback(message: _messageKey!.tr),
          FilledButton(onPressed: _busy ? null : _finish, child: Text('signIn'.tr)),
        ] else ...[
          V2Notice(title:profileText('Xác minh bảo mật','Security verification'),
            message:profileText('Bạn có thể được yêu cầu xác thực lại trước khi đổi mật khẩu.','You may need to verify your identity before changing your password.')),
          const SizedBox(height: 20),
          Form(key: _form, child: AutofillGroup(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_needsReauth) ...[
                AuthPasswordField(key: const Key('initial-current-password'),
                  v2Label:true,controller: _current, label: 'authCurrentPassword'.tr,hint:profileText('Nhập mật khẩu hiện tại','Enter current password'), enabled: !_busy,
                  helper: widget.requireCurrent?null:'authRecentLoginHint'.tr),
                const SizedBox(height: 16),
              ],
              AuthPasswordField(key: const Key('initial-new-password'), v2Label:true,controller: _password,
                label: 'authNewPassword'.tr,hint:profileText('Nhập mật khẩu mới','Enter new password'), isNew: true, enabled: !_busy,
                helper: 'authDemoPasswordPolicy'.trArgs(['${widget.minimum}']), validate: _validate),
              const SizedBox(height: 16),
              AuthPasswordField(key: const Key('initial-confirm-password'), v2Label:true,controller: _confirm,
                label: 'authConfirmPassword'.tr,hint:profileText('Nhập lại mật khẩu mới','Repeat new password'), isNew: true, enabled: !_busy,
                validate: (value) => value == _password.text ? null : 'authPasswordMismatch'.tr),
              if (_messageKey != null) ...[
                const SizedBox(height: 12),
                AuthInlineFeedback(message: _messageKey!.tr,
                  onDismiss: _busy ? null : () => setState(() => _messageKey = null)),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(key: const Key('initial-change-submit'),
                onPressed: _busy ? null : _submit,icon:const Icon(Icons.lock_outline),label:Text(profileText('Lưu thay đổi','Save changes'))),
              if(widget.canDefer)OutlinedButton(onPressed:_busy?null:()=>Navigator.of(context).pop(),child:Text(profileText('Thiết lập sau','Set up later'))),
            ],
          ))),
        ],
        if (_busy) const LinearProgressIndicator(),
      ]),
    ),
  );
}
