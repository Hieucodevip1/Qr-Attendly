import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

/// Actions returned by [InitialPasswordNoticeSheet].
class InitialPasswordNoticeAction {
  static const String change = 'change';
  static const String later = 'later';
  static const String never = 'never';
}

/// Design Studio V2 "Bảo vệ tài khoản" notice shown over the home screen for
/// demo accounts that still use the initial password.
class InitialPasswordNoticeSheet extends StatelessWidget {
  const InitialPasswordNoticeSheet({super.key});

  static Future<String?> show(BuildContext context) => showDialog<String>(
    context: context,
    barrierColor: const Color(0x80081224),
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: const SingleChildScrollView(child: InitialPasswordNoticeSheet()),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Container(
      key: const Key('initial-password-notice'),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(22),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38, height: 4,
                  decoration: BoxDecoration(color: p.border,
                    borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: Text('initialPasswordNoticeTitle'.tr,
                  style: TextStyle(color: p.ink, fontSize: 20,
                    fontWeight: FontWeight.w800, letterSpacing: -.4))),
                IconButton(
                  key: const Key('initial-password-close'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: p.muted),
                ),
              ]),
              const SizedBox(height: 4),
              Text('initialPasswordNoticeBody'.tr,
                style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.55)),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('initial-password-change'),
                onPressed: () => Navigator.pop(context, InitialPasswordNoticeAction.change),
                icon: const Icon(Icons.lock_outline_rounded, size: 19),
                label: Text('initialPasswordChangeNow'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('initial-password-later'),
                onPressed: () => Navigator.pop(context, InitialPasswordNoticeAction.later),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.ink,
                  backgroundColor: p.panel,
                  minimumSize: const Size.fromHeight(52),
                  side: BorderSide(color: p.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: Text('initialPasswordLater'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              const SizedBox(height: 10),
              TextButton(
                key: const Key('initial-password-never'),
                onPressed: () => Navigator.pop(context, InitialPasswordNoticeAction.never),
                style: TextButton.styleFrom(
                  foregroundColor: p.accent,
                  backgroundColor: p.accentSoft,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: Text(Get.locale?.languageCode=='vi'?'Không nhắc lại lời nhắc demo':'initialPasswordNever'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
