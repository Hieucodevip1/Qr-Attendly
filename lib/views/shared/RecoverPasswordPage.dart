import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/PhoneAccountRecovery.dart';

/// Design Studio V2 "Quên mật khẩu": choose a verified recovery channel.
/// Email sends a Firebase reset link; phone opens the verified SMS flow.
class RecoverPasswordPage extends StatefulWidget {
  const RecoverPasswordPage({super.key});
  @override
  State<RecoverPasswordPage> createState() => _RecoverPasswordPageState();
}

class _RecoverPasswordPageState extends State<RecoverPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _info = TextEditingController();
  String _method = 'email';
  bool _busy = false;
  String? _feedbackKey;
  bool _feedbackSuccess = false;

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    if (arguments is String && arguments.trim().isNotEmpty) {
      final value = arguments.trim();
      _method = value.contains('@') ? 'email' : 'phone';
      _info.text = value;
    }
  }

  @override
  void dispose() {
    _info.dispose();
    super.dispose();
  }

  void _clearFeedback() {
    if (mounted && _feedbackKey != null) setState(() => _feedbackKey = null);
  }

  void _feedback(String key, {bool success = false}) {
    if (mounted) setState(() { _feedbackKey = key; _feedbackSuccess = success; });
  }

  Future<void> _submit() async {
    if (_busy) return;
    _clearFeedback();
    if (_form.currentState?.validate() != true) return;
    if (_method == 'phone') {
      final recovered = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const PhoneAccountRecovery()));
      if (mounted && recovered == true) _feedback('authResetSuccess', success: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _info.text.trim());
      _feedback('authResetIfExists', success: true);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found') {
        _feedback('authResetIfExists', success: true);
      } else {
        _feedback(authFailureMessageKey(error.code, localDemo: RestApiConfig.localDemo));
      }
    } catch (_) {
      _feedback('authEmailLoginFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _backToSignIn() {
    if (_busy) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).maybePop();
    } else {
      Get.offNamed('/AccountType');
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(alignment: Alignment.centerLeft, child: AuthBrandMark(size: 48)),
              const SizedBox(height: 12),
              Text('recoverTitle'.tr, style: TextStyle(color: p.ink, fontSize: 25,
                height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -.8)),
              const SizedBox(height: 8),
              Text('recoverSubtitle'.tr, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
              const SizedBox(height: 22),
              AuthChoiceField(
                label: 'recoverMethodLabel'.tr,
                selected: _method,
                icon: Icons.tune_rounded,
                options: {
                  'email': 'recoverMethodEmail'.tr,
                  'phone': 'recoverMethodPhone'.tr,
                },
                changed: (value) {
                  if (_busy || value == null) return;
                  setState(() {
                    _method = value;
                    _feedbackKey = null;
                  });
                },
              ),
              const SizedBox(height: 14),
              AuthTextField(
                controller: _info,
                enabled: !_busy,
                onChanged: (_) => _clearFeedback(),
                label: 'recoverInfoLabel'.tr,
                hint: 'recoverInfoHint'.tr,
                keyboard: _method == 'email'
                    ? TextInputType.emailAddress : TextInputType.phone,
                autofill: _method == 'email'
                    ? const [AutofillHints.email] : const [AutofillHints.telephoneNumber],
                validate: (value) => _method == 'email' && !value.trim().contains('@')
                    ? 'authInvalidEmail'.tr : null,
              ),
              if (_feedbackKey != null) ...[
                const SizedBox(height: 14),
                AuthInlineFeedback(
                  key: const Key('recover-feedback'),
                  message: _feedbackKey!.tr,
                  success: _feedbackSuccess,
                  onDismiss: _clearFeedback,
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('recover-submit'),
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.mail_outline_rounded, size: 20),
                label: Text('recoverSendCode'.tr, style: const TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 15)),
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
              ),
              AuthFooterPrompt(
                prompt: '',
                action: 'recoverBackToSignIn'.tr,
                actionKey: const Key('recover-back'),
                onPressed: _backToSignIn,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
