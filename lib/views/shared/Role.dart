import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/app_contact.dart';
import 'package:qr_attendly/controllers/Shared/RoleController.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class Role extends StatelessWidget {
  final RoleController controller = Get.find();
  final UserSessionController sessionController = Get.find();

  Role({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Obx(() {
      final signIn = controller.authAction.value == 'Sign In';
      return AuthEntryShell(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('selectYourRole'.tr,
              style: TextStyle(color: p.ink, fontSize: 27,
                fontWeight: FontWeight.w800, letterSpacing: -.5)),
            const SizedBox(height: 8),
            Text('chooseRole'.tr,
              style: TextStyle(color: p.muted, height: 1.45)),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: p.field, borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Row(children: [
                Expanded(child: _modeButton(
                  p, 'signIn'.tr, signIn, () => controller.setAction('Sign In'))),
                Expanded(child: _modeButton(
                  p, 'signUp'.tr, !signIn, () => controller.setAction('Sign Up'))),
              ]),
            ),
            const SizedBox(height: 24),
            _roleOption(
              p: p, icon: Icons.school_rounded, label: 'student'.tr,
              detail: 'authStudentDetail'.tr,
              onTap: () {
                sessionController.setRole(UserRole.student);
                controller.navigateToRole('student');
              },
            ),
            const SizedBox(height: 12),
            _roleOption(
              p: p, icon: Icons.co_present_rounded, label: 'lecturer'.tr,
              detail: 'authLecturerDetail'.tr,
              onTap: () {
                sessionController.setRole(UserRole.lecturer);
                controller.navigateToRole('lecture');
              },
            ),
            const SizedBox(height: 24),
            Center(child: Text('developerContact'.trArgs([AppContact.email]),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 12))),
          ],
        ),
      );
    });
  }

  Widget _modeButton(AuthPalette p, String label, bool selected, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        backgroundColor: selected ? p.button : Colors.transparent,
        foregroundColor: selected ? Colors.white : p.muted,
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(label, textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }

  Widget _roleOption({
    required AuthPalette p, required IconData icon,
    required String label, required String detail, required VoidCallback onTap,
  }) {
    return Material(
      color: p.field, shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 46, height: 46,
              decoration: BoxDecoration(
                color: p.accentSoft, borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: p.accent, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: p.ink,
                  fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text(detail, style: TextStyle(color: p.muted, fontSize: 12, height: 1.35)),
              ],
            )),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: p.accent),
          ]),
        ),
      ),
    );
  }
}
