import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Only local presentation state. It cannot grant a role or a permission.
const onboardingGuideKey = 'onboardingGuideVersion';
const onboardingGuideVersion = 1;

bool needsOnboarding(Object? completedVersion) =>
    completedVersion != onboardingGuideVersion;

enum OnboardingChoice { school, personal, register, skip }

/// A lightweight, offline first-run assistant. Uses existing sign-in routes;
/// it never collects credentials, selects a role, or prompts OS permissions.
class OnboardingGuide extends StatelessWidget {
  final bool schoolSignInAvailable;
  final ValueChanged<OnboardingChoice>? onChoice;
  final bool busy;

  const OnboardingGuide({
    super.key,
    required this.schoolSignInAvailable,
    this.onChoice,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          Icon(Icons.smart_toy_outlined, color: colors.primary, size: 32),
          const SizedBox(width: 12),
          Expanded(child: Text('QIRI · ${'onboardingTitle'.tr}',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        Text('onboardingIntro'.tr),
        const SizedBox(height: 20),
        if (onChoice != null) ...[
          if (schoolSignInAvailable) _choice(context, OnboardingChoice.school,
            Icons.school_outlined, 'onboardingSchool', 'onboardingSchoolHint')
          else Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('onboardingSchoolUnavailable'.tr)),
          _choice(context, OnboardingChoice.personal, Icons.person_outline,
            'onboardingPersonal', 'onboardingPersonalHint'),
          _choice(context, OnboardingChoice.register, Icons.person_add_alt_1_outlined,
            'onboardingRegister', 'onboardingRegisterHint'),
        ] else ...[
          _tip(context, Icons.school_outlined, 'onboardingSchool', 'onboardingSchoolHint'),
          _tip(context, Icons.person_outline, 'onboardingPersonal', 'onboardingPersonalHint'),
          _tip(context, Icons.person_add_alt_1_outlined, 'onboardingRegister', 'onboardingRegisterHint'),
        ],
        const Divider(height: 28),
        _tip(context, Icons.notifications_none, 'onboardingNotification', 'onboardingNotificationHint'),
        _tip(context, Icons.qr_code_scanner, 'onboardingCamera', 'onboardingCameraHint'),
        if (onChoice != null) TextButton(
          key: const Key('onboarding-skip'),
          onPressed: busy ? null : () => onChoice!(OnboardingChoice.skip),
          child: Text('onboardingSkip'.tr),
        ),
      ],
    );
  }

  Widget _choice(BuildContext context, OnboardingChoice choice,
      IconData icon, String title, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: OutlinedButton(
      key: ValueKey('onboarding-${choice.name}'),
      onPressed: busy ? null : () => onChoice!(choice),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(children: [
        Icon(icon, size: 24),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(hint.tr, style: Theme.of(context).textTheme.bodySmall),
          ],
        )),
        const Icon(Icons.chevron_right_rounded),
      ]),
    ),
  );

  Widget _tip(BuildContext context, IconData icon, String title, String hint) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title.tr, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(hint.tr, style: Theme.of(context).textTheme.bodySmall),
          ])),
      ]),
    );
}

/// Signed-in users can reopen the guide without changing their session.
class OnboardingHelpPage extends StatelessWidget {
  const OnboardingHelpPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('onboardingTitle'.tr)),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: const OnboardingGuide(schoolSignInAvailable: true),
    ),
  );
}
