import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/controllers/Shared/WelcomeController.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class WelcomePage extends StatelessWidget {
  WelcomePage({super.key});
  final WelcomeController controller = Get.put(WelcomeController());

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthShell(
      showBack: false,
      trailing: _languageMenu(context, p),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: p.accentSoft, borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('welcomeHeadline'.tr, style: TextStyle(
                  color: p.ink, fontSize: 27, height: 1.17,
                  fontWeight: FontWeight.w800, letterSpacing: -.6,
                )),
                const SizedBox(height: 10),
                Text('welcomeShortDetail'.tr, style: TextStyle(
                  color: p.muted, fontSize: 14, height: 1.4,
                )),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _feature(p, Icons.calendar_month_outlined, 'welcomeSchedule'.tr),
          const SizedBox(height: 14),
          _feature(p, Icons.qr_code_scanner_rounded, 'welcomeAttendance'.tr),
          const SizedBox(height: 14),
          _feature(p, Icons.notifications_none_rounded, 'welcomeNotifications'.tr),
          const SizedBox(height: 26),
          FilledButton(
            onPressed: () => Get.toNamed('/AccountSignIn'),
            style: FilledButton.styleFrom(
              backgroundColor: p.button, foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            ),
            child: Text('signIn'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () {
              if (AccountV2.enabled) {
                Get.toNamed('/AccountSignUp');
              } else {
                controller.handleAuthMode('Sign Up');
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: p.accent,
              minimumSize: const Size.fromHeight(52),
              side: BorderSide(color: p.border),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            ),
            child: Text('createAccount'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _feature(AuthPalette p, IconData icon, String label) => Row(children: [
    Icon(icon, color: p.accent, size: 22),
    const SizedBox(width: 12),
    Expanded(child: Text(label, style: TextStyle(color: p.ink, fontSize: 14))),
  ]);

  Widget _languageMenu(BuildContext context, AuthPalette p) {
    if (!Get.isRegistered<LocaleController>()) return const SizedBox.shrink();
    final locale = Get.find<LocaleController>();
    return Obx(() => PopupMenuButton<Locale>(
      tooltip: 'selectLanguage'.tr,
      initialValue: locale.currentLocale.value,
      onSelected: locale.setLocale,
      color: p.panel,
      itemBuilder: (_) => const [
        PopupMenuItem(value: LocaleController.vietnameseLocale, child: Text('Tiếng Việt')),
        PopupMenuItem(value: LocaleController.englishLocale, child: Text('English')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.language_rounded, color: p.accent, size: 19),
          const SizedBox(width: 4),
          Text(locale.isVietnamese ? 'VI' : 'EN',
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
        ]),
      ),
    ));
  }
}
