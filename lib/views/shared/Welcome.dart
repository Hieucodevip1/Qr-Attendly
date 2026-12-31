import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/QiriFace.dart';

/// First screen of the Design Studio V2 onboarding: QIRI greeting followed by
/// the account type chooser.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  void _continue() {
    try {
      GetStorage().write(onboardingGuideKey, onboardingGuideVersion);
    } catch (_) {
      // Preferences are optional; the login flow still works.
    }
    Get.toNamed('/AccountType');
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthShell(
      showBack: false,
      centerVertically: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _continue,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const QiriFace(size: 113),
                  const SizedBox(height: 30),
                  Text('authWelcomeTitle'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.ink, fontSize: 25, height: 1.2,
                      fontWeight: FontWeight.w800, letterSpacing: -.8)),
                  const SizedBox(height: 13),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 285),
                    child: Text('authWelcomeSubtitle'.tr,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.muted, fontSize: 14, height: 1.5)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('welcome-continue'),
                onPressed: _continue,
                style: FilledButton.styleFrom(
                  backgroundColor: p.button, foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.arrow_forward_rounded, size: 20),
                  const SizedBox(width: 8),
                  Text('authContinue'.tr, style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 16)),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
