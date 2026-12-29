import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/controllers/Shared/SignOutController.dart';
import 'package:qr_attendly/controllers/Shared/ThemeController.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';

class Settings extends StatelessWidget {
  Settings({super.key});
  final UserSessionController sessionController =
      Get.find<UserSessionController>();
  final ThemeController themeController = Get.put(ThemeController());
  final Signoutcontroller _signOut = Get.put(Signoutcontroller());
  final LocaleController localeController = Get.find<LocaleController>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'settings'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              _sectionTitle('account'.tr),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: theme.onSecondary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    _buildListTile(
                      icon: Icons.person,
                      title: 'profile'.tr,
                      onTap: () {
                        final box = GetStorage();
                        final role = box.read('role');

                        if (role == 'student') {
                          Get.toNamed('/Student_Profile');
                        } else if (role == 'lecture') {
                          Get.toNamed('/Lecture_Profile');
                        }
                      },
                      context: context,
                    ),
                    if (AccountV2.enabled) _buildListTile(
                      icon: Icons.swap_horiz_rounded,
                      title: 'workspaceTitle'.tr,
                      onTap: () async {
                        final box = GetStorage();
                        if (!kIsWeb) await NotificationService.clearTokenOnSignOut();
                        await box.remove('role');
                        await box.remove('schoolId');
                        sessionController.clearSession();
                        Get.offAllNamed('/AccountWorkspace', arguments: const WorkspaceEntryIntent.personal());
                      },
                      context: context,
                    ),
                    _buildListTile(
                      icon: Icons.logout_rounded,
                      title: 'signOut'.tr,
                      onTap: () {
                        Get.defaultDialog(
                          title: 'signOut'.tr,
                          middleText: 'signOutConfirm'.tr,
                          textCancel: 'cancel'.tr,
                          textConfirm: 'signOut'.tr,
                          confirmTextColor: Colors.white,
                          buttonColor: Colors.redAccent,
                          onConfirm: () {
                            _signOut.signOutUser();
                            sessionController.clearSession();
                          },
                        );
                      },
                      context: context,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _sectionTitle('general'.tr),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: theme.onSecondary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    _buildListTile(
                      icon: Icons.language,
                      title: 'language'.tr,
                      trailing: Obx(
                        () => Text(
                          localeController.currentLanguageName,
                          style: TextStyle(color: theme.onPrimary),
                        ),
                      ),
                      onTap: () => _showLanguageDialog(context),
                      context: context,
                    ),
                    _buildListTile(
                      icon: Icons.nightlight_round,
                      title: 'theme'.tr,
                      trailing: Obx(
                        () => Switch(
                          activeColor: theme.onPrimary,
                          value: themeController.isDarkMode.value,
                          onChanged: (value) {
                            themeController.toggleTheme();
                          },
                        ),
                      ),
                      onTap: () {},
                      context: context,
                    ),
                    _buildListTile(
                      icon: Icons.star_border,
                      title: 'rateUs'.tr,
                      onTap: () {},
                      context: context,
                    ),
                    if (!StagingConfig.enabled) _buildListTile(
                      icon: Icons.help_outline_rounded,
                      title: 'onboardingTitle'.tr,
                      onTap: () => Get.to(() => const OnboardingHelpPage()),
                      context: context,
                    ),
                    _buildListTile(
                      icon: Icons.info_outline,
                      title: 'about'.tr,
                      onTap: () => Get.toNamed('/About'),
                      context: context,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _sectionTitle('privacyTerms'.tr),
              const SizedBox(height: 20),
              Container(
                decoration: BoxDecoration(
                  color: theme.onSecondary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    _buildListTile(
                      icon: Icons.privacy_tip_outlined,
                      title: 'privacyPolicy'.tr,
                      onTap: () => Get.toNamed('/PrivacyPolicy'),
                      context: context,
                    ),
                    _buildListTile(
                      icon: Icons.document_scanner_outlined,
                      title: 'termsConditions'.tr,
                      onTap: () => Get.toNamed('/TermsConditions'),
                      context: context,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) => Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.grey,
        ),
      );

  void _showLanguageDialog(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    Get.dialog(
      AlertDialog(
        backgroundColor: theme.surface,
        title: Text('selectLanguage'.tr),
        content: Obx(
          () => RadioGroup<Locale>(
            groupValue: localeController.currentLocale.value,
            onChanged: (locale) {
              if (locale != null) localeController.setLocale(locale);
              Get.back();
            },
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<Locale>(
                  title: Text('English'),
                  value: LocaleController.englishLocale,
                ),
                RadioListTile<Locale>(
                  title: Text('Tiếng Việt'),
                  value: LocaleController.vietnameseLocale,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildListTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Widget? trailing,
    required BuildContext context,
  }) {
    final theme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: theme.onPrimary),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: theme.onPrimary,
        ),
      ),
      trailing:
          trailing ??
          Icon(Icons.arrow_forward_ios, size: 16, color: theme.onPrimary),
      onTap: onTap,
    );
  }
}
