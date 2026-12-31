import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/QiriFace.dart';

/// Design Studio V2 "Chọn tài khoản": splits school-issued accounts from
/// personal accounts before any credential is requested.
class AccountTypePage extends StatelessWidget {
  const AccountTypePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthShell(
      showBack: true,
      v2Entry: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Align(alignment: Alignment.centerLeft, child: QiriFace(size: 51)),
          const SizedBox(height: 14),
          Text('accountTypeTitle'.tr, style: TextStyle(color: p.ink, fontSize: 25,
            height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -.8)),
          const SizedBox(height: 7),
          Text('accountTypeSubtitle'.tr, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
          const SizedBox(height: 21),
          _choice(p,
            key: const Key('account-type-school'),
            icon: Icons.business_outlined,
            title: 'accountTypeSchool'.tr,
            subtitle: 'accountTypeSchoolHint'.tr,
            active: true,
            onTap: () => Get.toNamed('/SchoolLogin'),
          ),
          const SizedBox(height: 9),
          _choice(p,
            key: const Key('account-type-personal'),
            icon: Icons.person_outline_rounded,
            title: 'accountTypePersonal'.tr,
            subtitle: 'accountTypePersonalHint'.tr,
            onTap: () => Get.toNamed('/AccountSignIn'),
          ),
          const SizedBox(height: 9),
          _choice(p,
            key: const Key('account-type-register'),
            icon: Icons.person_add_alt_1_outlined,
            title: 'accountTypeRegister'.tr,
            subtitle: 'accountTypeRegisterHint'.tr,
            onTap: () => Get.toNamed('/AccountSignUp'),
          ),
        ],
      ),
    );
  }

  Widget _choice(AuthPalette p, {
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Material(
      key: key,
      color: active ? p.accentSoft : p.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesign.radius),
        side: BorderSide(color: active ? p.accent.withValues(alpha: .40) : p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(
                color: active ? p.panel.withValues(alpha: .65) : p.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: p.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: TextStyle(color: p.ink, fontSize: 14.5,
                  fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(color: p.muted, fontSize: 12, height: 1.4)),
              ],
            )),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: p.muted, size: 22),
          ]),
        ),
      ),
    );
  }
}
