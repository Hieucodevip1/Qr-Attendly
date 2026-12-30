import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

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
  final bool compact;

  const OnboardingGuide({
    super.key,
    required this.schoolSignInAvailable,
    this.onChoice,
    this.busy = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final p=AuthPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if(onChoice!=null)...[
          const Align(alignment:Alignment.centerLeft,child:AuthQiriMark()),
          const SizedBox(height:14),
          Text(Get.locale?.languageCode=='vi'?'Chọn tài khoản':'Choose your account',
            style:TextStyle(color:p.ink,fontSize:24,fontWeight:FontWeight.w800,letterSpacing:-.5)),
        ]else Row(children: [
          Icon(Icons.smart_toy_outlined, color: colors.primary, size: 32),
          const SizedBox(width: 12),
          Expanded(child: Text('QIRI · ${'onboardingTitle'.tr}',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        Text(compact?(Get.locale?.languageCode=='vi'?'Bạn muốn sử dụng QR Attendly với loại tài khoản nào?':'Which account would you like to use with QR Attendly?'):'onboardingIntro'.tr,style:TextStyle(color:p.muted,fontSize:12.5,height:1.5)),
        const SizedBox(height: 20),
        if (onChoice != null) ...[
          if (schoolSignInAvailable) _choice(context, OnboardingChoice.school,
            Icons.account_balance_outlined, 'onboardingSchool', 'onboardingSchoolHint')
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
        if(!compact)...[
          const Divider(height:28),
          _tip(context, Icons.notifications_none, 'onboardingNotification', 'onboardingNotificationHint'),
          _tip(context, Icons.qr_code_scanner, 'onboardingCamera', 'onboardingCameraHint'),
        ],
        if (onChoice != null&&!compact) TextButton(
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
        backgroundColor:choice==OnboardingChoice.school?AuthPalette.of(context).accentSoft:AuthPalette.of(context).panel,
        side:BorderSide(color:choice==OnboardingChoice.school?AuthPalette.of(context).accent:AuthPalette.of(context).border),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(children: [
        Container(width:36,height:36,decoration:BoxDecoration(
          color:AuthPalette.of(context).accentSoft,borderRadius:BorderRadius.circular(12)),
          child:Icon(icon,size:19,color:AuthPalette.of(context).accent)),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(compact?_compactTitle(choice):title.tr, style: TextStyle(color:AuthPalette.of(context).ink,fontSize:14,fontWeight:FontWeight.w700)),
            const SizedBox(height: 3),
            Text(compact?_compactHint(choice):hint.tr, style: TextStyle(color:AuthPalette.of(context).muted,fontSize:12.5,height:1.5)),
          ],
        )),
        const Icon(Icons.chevron_right_rounded),
      ]),
    ),
  );

  String _compactTitle(OnboardingChoice choice){
    final vi=Get.locale?.languageCode=='vi';
    return switch(choice){
      OnboardingChoice.school=>vi?'Tài khoản trường':'School account',
      OnboardingChoice.personal=>vi?'Tài khoản cá nhân':'Personal account',
      OnboardingChoice.register=>vi?'Chưa có tài khoản':'No account yet',
      OnboardingChoice.skip=>vi?'Bỏ qua':'Skip',
    };
  }
  String _compactHint(OnboardingChoice choice){
    final vi=Get.locale?.languageCode=='vi';
    return switch(choice){
      OnboardingChoice.school=>vi?'Đăng nhập với tài khoản được trường cấp':'Sign in with the account issued by your school',
      OnboardingChoice.personal=>vi?'Tự quản lý lịch, lớp học và giảng dạy':'Manage your own schedule, classes and teaching',
      OnboardingChoice.register=>vi?'Tạo tài khoản cá nhân mới':'Create a new personal account',
      OnboardingChoice.skip=>'',
    };
  }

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
