import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/controllers/Shared/WelcomeController.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class WelcomePage extends StatefulWidget {
  final Object? Function()? readGuideVersion;
  final Future<void> Function()? markGuideComplete;

  const WelcomePage({super.key, this.readGuideVersion, this.markGuideComplete});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final WelcomeController controller = Get.put(WelcomeController());
  late final _preferences = GetStorage();
  late bool _showGuide = !StagingConfig.enabled && needsOnboarding(
    widget.readGuideVersion != null
        ? widget.readGuideVersion!()
        : _preferences.read(onboardingGuideKey),
  );
  bool _busy = false;
  bool _intro = false;
  Timer? _introTimer;

  @override
  void initState(){
    super.initState();
    _intro=_showGuide;
    if(_intro&&!AccountV2.enabled)_introTimer=Timer(const Duration(seconds:2),_revealGuide);
  }
  void _revealGuide(){
    _introTimer?.cancel();
    if(mounted&&_intro)setState(()=>_intro=false);
  }
  @override
  void dispose(){_introTimer?.cancel();super.dispose();}


  bool get _schoolAvailable => !StagingConfig.enabled &&
      AccountV2.enabled && RestApiConfig.configured;

  Future<void> _choose(OnboardingChoice choice) async {
    if (_busy) return;
    _introTimer?.cancel();
    setState(() => _busy = true);
    try {
      if (widget.markGuideComplete != null) {
        await widget.markGuideComplete!();
      } else {
        await _preferences.write(onboardingGuideKey, onboardingGuideVersion);
      }
    } catch (_) {
      // If preferences are unavailable, users can still sign in.
    }
    if (!mounted) return;
    setState(() { _showGuide = false; _intro=false; _busy = false; });
    if (StagingConfig.enabled) return;
    switch (choice) {
      case OnboardingChoice.school:
        if (_schoolAvailable) {
          Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => const SchoolAccountSignIn()));
        } else {
          Get.toNamed('/AccountSignIn');
        }
        break;
      case OnboardingChoice.personal:
        Get.toNamed('/AccountSignIn');
        break;
      case OnboardingChoice.register:
        if (AccountV2.enabled) {
          Get.toNamed('/AccountSignUp');
        } else {
          controller.handleAuthMode('Sign Up');
        }
        break;
      case OnboardingChoice.skip:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthEntryShell(
      showBack: AccountV2.enabled&&!_intro&&!StagingConfig.enabled,
      showBrand: !AccountV2.enabled,
      pinControls: AccountV2.enabled&&_intro,
      onBack: AccountV2.enabled?()=>setState((){_showGuide=true;_intro=true;}):null,
      centerBrand: true,
      child: _showGuide ? (_intro?GestureDetector(behavior:HitTestBehavior.opaque,onTap:_revealGuide,child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Center(child:AuthQiriMark(large:true)),
          const SizedBox(height:30),
          Text(profileText('Xin chào, tôi là QIRI!','Hi, I’m QIRI!'),textAlign:TextAlign.center,
            style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,color:p.ink)),
          const SizedBox(height:12),
          TweenAnimationBuilder<double>(tween:Tween(begin:0,end:1),
            duration:MediaQuery.of(context).disableAnimations?Duration.zero:const Duration(seconds:2),
            builder:(context,value,child)=>Opacity(opacity:value,child:child),
            child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:275),child:Text(
              AccountV2.enabled?profileText('Chào mừng bạn đến với QR Attendly. Cùng tôi quản lý lịch học, giảng dạy và điểm danh dễ dàng hơn.','Welcome to QR Attendly. Let’s make your learning day more organized.'):'onboardingQiriHello'.tr,
              textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:14,height:1.5))))),
          const SizedBox(height:30),
          FilledButton.icon(key:const Key('qiri-intro-continue'),onPressed:_revealGuide,
            icon:const Icon(Icons.arrow_forward_rounded,size:17),label:Text('onboardingQiriContinue'.tr)),
          TextButton(key:const Key('onboarding-skip'),onPressed:_busy?null:()=>_choose(OnboardingChoice.skip),child:Text('onboardingSkip'.tr)),
        ],
      )):OnboardingGuide(
        schoolSignInAvailable: _schoolAvailable,
        onChoice: _choose,
        busy: _busy,compact:AccountV2.enabled,
      )) : AccountV2.enabled&&!StagingConfig.enabled ? Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          OnboardingGuide(schoolSignInAvailable:_schoolAvailable,onChoice:_choose,busy:_busy,
            compact:true),
          TextButton.icon(key:const Key('onboarding-reopen'),
            onPressed:()=>setState((){_showGuide=true;_intro=false;}),
            icon:const Icon(Icons.help_outline_rounded),label:Text('onboardingTitle'.tr)),
        ],
      ) : Column(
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
          if (!StagingConfig.enabled) TextButton.icon(
            key: const Key('onboarding-reopen'),
            onPressed: () => setState(() => _showGuide = true),
            icon: const Icon(Icons.help_outline_rounded),
            label: Text('onboardingTitle'.tr),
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

}
