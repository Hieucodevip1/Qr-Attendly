import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/views/shared/UserProfilePage.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/views/shared/InitialDemoPasswordPage.dart';
import 'package:qr_attendly/views/shared/SmartTimetableImportPage.dart';
import 'package:qr_attendly/views/shared/AccountManagementPages.dart';
import 'package:qr_attendly/views/shared/TeachingSchedulePage.dart';
import 'package:qr_attendly/views/shared/IndependentClassesPage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/views/shared/ReviewSchools.dart';
import 'package:qr_attendly/views/shared/SchoolRegistrationPage.dart';
import 'package:qr_attendly/views/shared/SchoolDashboard.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/services/SchoolMembershipService.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/app_contact.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/models/LegacyAccountAccess.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';
import 'package:qr_attendly/services/LegacyAccountService.dart';
import 'package:qr_attendly/services/MembershipRequestService.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/services/WorkspacePush.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';

/// Identity, requests and trusted memberships are separate. Account V2
/// memberships enter only the new workspace; legacy access is independently verified.
class AccountWorkspace extends StatefulWidget {
  const AccountWorkspace({super.key});
  @override
  State<AccountWorkspace> createState() => _AccountWorkspaceState();
}

class _AccountWorkspaceState extends State<AccountWorkspace> {
  final _form = GlobalKey<FormState>();
  bool _needsPasswordChange=false,_initialPasswordPending=false,_canDeferPassword=false,_profileGateUnavailable=false,_onboardingComplete=false;
  bool _loading = true, _busy = false, _profileError = false, _requestError = false;
  bool _membershipError = false, _schoolApiWarning = false;
  String _accountStatus='active';
  List<SchoolMembership> _memberships = [];
  User? _user;
  LegacyAccountLookup? _legacy;
  List<SchoolInfo> _schools = [];
  List<SchoolMembershipRequest> _requests = [];
  String _school = '', _role = SchoolMembershipRequest.student;
  String _independentYear='',_independentSemester='';
  DateTime? _lastVerificationSent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _needsPasswordChange=false;_initialPasswordPending=false;_canDeferPassword=false;_profileGateUnavailable=false;_onboardingComplete=false;
      _profileError = false;
      _membershipError = false;
      _schoolApiWarning = false;
      _accountStatus='active';
      _memberships = [];
      _requestError = false;
      _legacy = null;
      _requests = [];
      _schools = [];
      _user = null;
    });
    final auth = FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    LegacyAccountLookup? legacy;
    var profileError = false, requestError = false;
    var schools = <SchoolInfo>[];
    var requests = <SchoolMembershipRequest>[];
    User? user;
    var membershipError = false, schoolApiWarning = false;
    String accountStatus='active';
    var memberships = <SchoolMembership>[];
    var needsPasswordChange=false,initialPasswordPending=false,canDeferPassword=false,profileGateUnavailable=false,onboardingComplete=false;
    try {
      if (uid != null) {
        user = auth.currentUser;
        try {
          await user!.reload();
          user = auth.currentUser;
          if (user?.uid != uid) throw StateError('Account changed.');
          if(user?.emailVerified==true&&RestApiConfig.configured){
            try{
              final client=attendanceClient(uid);
              try{
                final result=await client.accountLifecycle('status');
                requireAttendanceAccount(uid);
                if(result['uid']==uid&&result['status'] is String)accountStatus=result['status'] as String;
              }finally{client.close();}
            }catch(_){/* API and rules still enforce restrictions. */}
          }
          if(accountStatus=='active'&&user?.emailVerified==true&&RestApiConfig.configured){
            final client=attendanceClient(uid);
            try{
              final profile=await client.profile();requireAttendanceAccount(uid);
              needsPasswordChange=profile['mustChangePassword']==true;
              initialPasswordPending=profile['initialPasswordPending']==true;
              canDeferPassword=RestApiConfig.localDemo&&profile['canDeferPassword']==true;
              final personal=profile['personal'];
              onboardingComplete=personal is Map&&personal['onboardingComplete']==true;
            }catch(_){
              // A K46 account must not bypass its initial password gate when
              // the API is unavailable. Existing non-demo users stay usable.
              profileGateUnavailable=RestApiConfig.localDemo&&uid.startsWith('demo-k46-');
            }finally{client.close();}
          }
          if(needsPasswordChange||profileGateUnavailable)return;
          if(accountStatus=='active')legacy = await LegacyAccountService.inspectCurrentUser();
        } catch (_) {
          profileError = true;
        }
        if(accountStatus!='active')return;
        try {
          schools = await OrgService.watchSchools().first.timeout(const Duration(seconds: 12));
          requests = await MembershipRequestService.listMine();
        } catch (_) {
          requestError = true;
        }
        if (user?.emailVerified == true) {
          if(RestApiConfig.configured){
            // Only the verified Firebase token identifies the account. A failed
            // school sync never prevents loading already granted memberships.
            try{
              final client=attendanceClient(uid);
              try{
                final result=await client.claimSchoolApi();
                requireAttendanceAccount(uid);
                schoolApiWarning=result['partial']==true;
              }finally{client.close();}
            }catch(_){schoolApiWarning=true;}
          }
          try {
            memberships = await SchoolMembershipService.listMine(uid);
          } catch (_) {
            membershipError = true;
          }
        }
      }
    } finally {
      if (mounted) {
        if (auth.currentUser?.uid != uid) {
          setState(() { _user = null; _loading = false; });
        } else {
          setState(() {
            _user = user;
            _legacy = legacy;
            _schools = schools;
            _requests = requests;
            _memberships = memberships;
            _membershipError = membershipError;
            _schoolApiWarning = schoolApiWarning;
            _accountStatus=accountStatus;
            _needsPasswordChange=needsPasswordChange;_initialPasswordPending=initialPasswordPending;_canDeferPassword=canDeferPassword;_profileGateUnavailable=profileGateUnavailable;_onboardingComplete=onboardingComplete;
            _profileError = profileError;
            _requestError = requestError;
            _loading = false;
          });
        }
      }
    }
  }

  Future<void> _deferPassword() async {
    final uid=_user?.uid;
    if(_busy||!RestApiConfig.localDemo||!_canDeferPassword||uid==null)return;
    setState(()=>_busy=true);
    final client=attendanceClient(uid);
    try{
      final result=await client.deferInitialDemoPassword();
      requireAttendanceAccount(uid);
      if(result['deferred']!=true)throw StateError('Password deferral unavailable');
      if(mounted)await _load();
    }catch(_){
      if(mounted)showAlert('errorTitle'.tr,
        profileText('Không thể thiết lập sau. Vui lòng đăng nhập lại và thử lại.','Unable to defer. Sign in again and retry.'),Colors.red);
    }finally{
      client.close();
      if(mounted)setState(()=>_busy=false);
    }
  }

  String _schoolName(String id) {
    for (final s in _schools) {
      if (s.id == id) return s.name;
    }
    return id;
  }

  Future<void> _openMembership(SchoolMembership selected) async {
    if (_busy || _loading || _membershipError || _user?.emailVerified != true) return;
    final uid = _user!.uid;
    setState(() => _busy = true);
    try {
      final grant = await SchoolMembershipService.verify(uid, selected);
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      final user = FirebaseAuth.instance.currentUser;
      final signOut = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (routeContext) =>
        SchoolDashboard(membership: grant, schoolName: grant.independentTerm?.title ?? _schoolName(grant.schoolId), accountUid: uid,
          displayName: user?.displayName ?? '', email: user?.email ?? '',
          onSwitchSchool: () { Navigator.of(routeContext).pop(false); },
          onSignOut: () { Navigator.of(routeContext).pop(true); })));
      if (mounted && signOut == true) {
        setState(() => _busy = false);
        await _signOut();
        return;
      }
      if (mounted) await _load();
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'dashboardMembershipUnavailable'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateLegacy(LegacyAccountAccess expected) async {
    if (AccountV2.strict || _busy) return;
    setState(() => _busy = true);
    try {
      final uid = _user?.uid;
      final access = await LegacyAccountService.resolveCurrentUser();
      if (uid == null || uid != FirebaseAuth.instance.currentUser?.uid ||
          access == null || access.schoolId != expected.schoolId ||
          access.storedRole != expected.storedRole) {
        throw StateError('Profile changed.');
      }
      final box = GetStorage();
      await box.write('role', access.storedRole);
      await box.write('schoolId', access.schoolId);
      if (Get.isRegistered<UserSessionController>()) {
        Get.find<UserSessionController>().setRole(
          access.lecturer ? UserRole.lecturer : UserRole.student);
      }
      if (!mounted) return;
      if (!kIsWeb) NotificationService.initialize().catchError((Object error) {
        debugPrint('Notification setup skipped: $error');
      });
      Get.offAllNamed(access.lecturer ? '/LectureNavigation' : '/StudentNavigation');
    } catch (_) {
      final box = GetStorage();
      await box.remove('role');
      await box.remove('schoolId');
      if (Get.isRegistered<UserSessionController>()) {
        Get.find<UserSessionController>().clearSession();
      }
      if (mounted) showAlert('errorTitle'.tr, 'authProfileUnavailable'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyEmail() async {
    if (_busy || _user == null) return;
    if (_lastVerificationSent != null &&
        DateTime.now().difference(_lastVerificationSent!).inSeconds < 60) {
      showAlert('errorTitle'.tr, 'workspaceVerifyWait'.tr, Colors.orange);
      return;
    }
    setState(() => _busy = true);
    try {
      final current = FirebaseAuth.instance.currentUser;
      if (current == null || current.uid != _user!.uid) throw StateError('Account changed.');
      await current.sendEmailVerification();
      _lastVerificationSent = DateTime.now();
      if (mounted) showAlert('successTitle'.tr, 'workspaceVerificationSent'.tr, Colors.green);
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'workspaceActionFailed'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestMembership() async {
    if (_busy || _requestError || _profileError || _user?.emailVerified != true ||
        _form.currentState?.validate() != true) return;
    final request = SchoolMembershipRequest(schoolId: _school, requestedRole: _role);
    if (_requests.any((r) => r.id == request.id) ||
        _memberships.any((m) => m.id == request.id) ||
        (!AccountV2.strict && _legacy?.access?.schoolId == _school &&
         _role == (_legacy!.access!.lecturer ? SchoolMembershipRequest.lecturer
             : SchoolMembershipRequest.student))) {
      showAlert('errorTitle'.tr, 'workspaceAlreadyRequested'.tr, Colors.orange);
      return;
    }
    setState(() => _busy = true);
    try {
      if (FirebaseAuth.instance.currentUser?.uid != _user?.uid) throw StateError('Account changed.');
      await MembershipRequestService.submit(request);
      if (!mounted) return;
      setState(() { _school = ''; });
      showAlert('successTitle'.tr, 'workspaceRequestSent'.tr, Colors.green);
      await _load();
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'workspaceActionFailed'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Clear the local scope even when the current account has no profile.
      final box = GetStorage();
      await box.remove('role');
      await box.remove('schoolId');
      if (Get.isRegistered<UserSessionController>()) {
        Get.find<UserSessionController>().clearSession();
      }
      final uid=FirebaseAuth.instance.currentUser?.uid;
      if(uid!=null){
        // Revoke the Account V2 device while the ID token is still valid.
        // Offline sign-out must still be possible; OS payloads are generic.
        try{await WorkspacePush.disable(uid,explicit:false);}catch(_){}
      }
      await FirebaseAuth.instance.signOut();
      Get.offAllNamed('/');
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'workspaceActionFailed'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final verified = _user?.emailVerified == true;
    final access = AccountV2.strict ? null : _legacy?.access;
    final official=_memberships.where((m)=>!m.independent).toList();
    final independent=_memberships.where((m)=>m.independent).toList()
      ..sort((a,b)=>b.independentTerm!.startAt.compareTo(a.independentTerm!.startAt));
    final years=independent.map((m)=>m.independentTerm!.academicYear).toSet().toList()..sort((a,b)=>b.compareTo(a));
    final year=years.contains(_independentYear)?_independentYear:'';
    final filtered=independent.where((m)=>(year.isEmpty||m.independentTerm!.academicYear==year)&&
      (_independentSemester.isEmpty||m.independentTerm!.semester==_independentSemester)).toList();
    return PopScope(canPop: !_busy, child: AuthShell(
      showBack: false,workspace:true,
      trailing: IconButton(
        onPressed: _busy || _loading ? null : _signOut,
        tooltip: 'signOut'.tr,
        icon: Icon(Icons.logout_rounded, color: p.accent),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('workspaceTitle'.tr, style: TextStyle(color: p.ink,
          fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -.5)),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (_user == null) ...[
          Text('workspaceSignInFirst'.tr, style: TextStyle(color: p.muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => Get.offAllNamed('/AccountSignIn'), child: Text('signIn'.tr)),
        ] else if(_needsPasswordChange||_profileGateUnavailable)...[
          Text(_needsPasswordChange?(_canDeferPassword
            ?profileText('Bạn đang dùng mật khẩu mặc định. Nên đổi để bảo vệ tài khoản. Bạn có thể thiết lập sau trong phiên demo này.','You are using the initial password. Change it to secure your account or defer for this demo session.')
            :profileText('Bạn cần đổi mật khẩu ban đầu trước khi tiếp tục.','Change the initial password before continuing.')):
            profileText('Chưa kiểm tra được trạng thái mật khẩu.','Unable to verify password status.')),
          if(_needsPasswordChange)FilledButton(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:_user!.uid))),
            child:Text(profileText('Đổi mật khẩu ngay','Change password now'))),
          if(_needsPasswordChange&&_canDeferPassword)
            OutlinedButton(key:const Key('defer-initial-demo-password'),onPressed:_busy?null:_deferPassword,
              child:Text(profileText('Thiết lập sau','Set up later'))),
          OutlinedButton(onPressed:_busy?null:_load,child:Text(profileText('Thử lại','Retry'))),
        ] else if(_accountStatus!='active')...[
          Text('accountRestricted'.tr,style:TextStyle(color:p.ink,fontSize:18,fontWeight:FontWeight.w700)),
          const SizedBox(height:10),
          Text('accountRestrictedHint'.tr,style:TextStyle(color:p.muted)),
          const SizedBox(height:12),
          FilledButton(onPressed:_busy?null:()async{
            await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AccountLifecyclePage(uid:_user!.uid)));
            if(mounted)await _load();
          },child:Text('accountLifecycleTitle'.tr)),
        ] else ...[
          Text(_user!.email ?? '', style: TextStyle(color: p.muted)),
          if(_initialPasswordPending&&RestApiConfig.localDemo)
            OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push<void>(
              MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:_user!.uid))),
              icon:const Icon(Icons.lock_outline),label:Text(profileText('Đổi mật khẩu mặc định','Change initial password'))),
          const SizedBox(height: 20),
          if (verified) ...[
            if(RestApiConfig.configured)...[
              OutlinedButton.icon(onPressed:_busy?null:()async{
                await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>UserProfilePage(uid:_user!.uid)));
                if(mounted)await _load();
              },icon:const Icon(Icons.person_outline),label:Text(profileText('Thông tin cá nhân','Personal profile'))),
              if(!_onboardingComplete)...[
                Text(profileText('Bạn có thể thiết lập hồ sơ trường hoặc bỏ qua và sử dụng độc lập.','Set up your school profile or skip and use the app independently.')),
                TextButton(onPressed:_busy?null:()async{
                  final client=attendanceClient(_user!.uid);
                  try{await client.profile(changes:{'onboardingComplete':true});if(mounted)await _load();}
                  catch(_){if(mounted)showAlert('errorTitle'.tr,'workspaceActionFailed'.tr,Colors.red);}
                  finally{client.close();}
                },child:Text(profileText('Bỏ qua, thiết lập sau','Skip for now'))),
              ],
            ],
            if(RestApiConfig.configured)OutlinedButton.icon(onPressed:_busy?null:()async{
              await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AccountLifecyclePage(uid:_user!.uid)));
              if(mounted)await _load();
            },icon:const Icon(Icons.manage_accounts_outlined),label:Text('accountLifecycleTitle'.tr)),
            ReviewEntry(key: ValueKey(_user!.uid), uid: _user!.uid,
              schoolNames: {for (final s in _schools) s.id: s.name}),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: p.accent,
                side: BorderSide(color: p.border), minimumSize: const Size.fromHeight(46)),
              onPressed: _busy ? null : () async {
                await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
                  SchoolRegistrationPage(uid: _user!.uid, email: _user!.email ?? '')));
                if (mounted) await _load();
              },
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add_business_outlined, color: p.accent, size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text('schoolRegister'.tr, textAlign: TextAlign.center)),
              ]),
            ),
            const SizedBox(height: 16),
          ],
          if (_schoolApiWarning && verified)
            _notice(p, 'schoolApiClaimPartial'.tr, Icons.sync_problem_outlined),
          if (_membershipError)
            _notice(p, 'dashboardMembershipUnavailable'.tr, Icons.cloud_off_outlined),
          if(verified&&RestApiConfig.configured&&_memberships.any((m)=>m.lecturer))...[
            FilledButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(
              builder:(_)=>TeachingSchedulePage(uid:_user!.uid))),
              icon:const Icon(Icons.calendar_month_outlined),label:Text('teachingScheduleTitle'.tr)),
            const SizedBox(height:16),
          ],
          if (verified && official.isNotEmpty) ...[
            Text('dashboardMySchools'.tr, style: TextStyle(color: p.ink,
              fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final member in official) Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(color: p.field, borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  key: ValueKey('membership-${member.id}'),
                  onTap: _busy ? null : () => _openMembership(member),
                  leading: Icon(Icons.school_outlined, color: p.accent),
                  title: Text(_schoolName(member.schoolId), style: TextStyle(color: p.ink,
                    fontWeight: FontWeight.w700)),
                  subtitle: Text('${member.role.tr} · ${'dashboardActive'.tr}',
                    style: TextStyle(color: p.muted)),
                  trailing: Icon(Icons.chevron_right, color: p.accent),
                )),
            ),
            const SizedBox(height: 16),
          ],
          if(verified&&RestApiConfig.configured)...[
            const SizedBox(height:12),
            Text('independentClasses'.tr,style:TextStyle(color:p.ink,fontSize:17,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),
            Text('independentDisclaimer'.tr,style:TextStyle(color:p.muted)),
            const SizedBox(height:8),
            if(independent.isNotEmpty)...[
              DropdownButton<String>(isExpanded:true,value:year,
                items:[DropdownMenuItem(value:'',child:Text('independentAllYears'.tr)),
                  for(final y in years)DropdownMenuItem(value:y,child:Text(y))],
                onChanged:(v)=>setState(()=>_independentYear=v??'')),
              DropdownButton<String>(isExpanded:true,value:_independentSemester,
                items:[DropdownMenuItem(value:'',child:Text('independentAllTerms'.tr)),
                  for(final t in ['1','2','3'])DropdownMenuItem(value:t,child:Text('${'ttSemester'.tr} $t'))],
                onChanged:(v)=>setState(()=>_independentSemester=v??'')),
              if(filtered.isEmpty)Text('independentNoClasses'.tr,style:TextStyle(color:p.muted)),
            ],
            for(final archived in [false,true])...[
              if(filtered.any((m)=>m.independentTerm!.archived==archived))
                Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text(
                  (archived?'independentPastTerms':'independentActiveTerms').tr,style:TextStyle(color:p.muted,fontWeight:FontWeight.w700))),
              for(final member in filtered.where((m)=>m.independentTerm!.archived==archived))
                ListTile(key:ValueKey('membership-${member.id}'),contentPadding:EdgeInsets.zero,
                  onTap:_busy?null:()=>_openMembership(member),leading:Icon(archived?Icons.history:Icons.class_outlined,color:p.accent),
                  title:Text(member.independentTerm!.title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
                  subtitle:Text([
                    if(member.independentTerm!.schoolName.isNotEmpty)member.independentTerm!.schoolName,
                    member.independentTerm!.sectionCode,
                    '${member.independentTerm!.academicYear} · ${'ttSemester'.tr} ${member.independentTerm!.semester}',
                    member.role.tr,
                  ].join(' · '),style:TextStyle(color:p.muted)),
                  trailing:Icon(Icons.chevron_right,color:p.accent)),
            ],
            OutlinedButton.icon(onPressed:_busy?null:()async{
              await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>CreateIndependentClassPage(
                uid:_user!.uid,initialSchool:_school.isEmpty?'':_schoolName(_school))));
              if(mounted)await _load();
            },icon:const Icon(Icons.add),label:Text('independentCreate'.tr)),
            OutlinedButton.icon(onPressed:_busy?null:()async{
              await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>SmartTimetableImportPage(
                uid:_user!.uid,initialSchool:_school.isEmpty?'':_schoolName(_school))));
              if(mounted)await _load();
            },icon:const Icon(Icons.upload_file),label:Text('smartImportTitle'.tr)),
            OutlinedButton.icon(onPressed:_busy?null:()async{
              await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>JoinIndependentClassPage(uid:_user!.uid)));
              if(mounted)await _load();
            },icon:const Icon(Icons.group_add_outlined),label:Text('independentJoin'.tr)),
            const SizedBox(height:16),
          ],
          if (_profileError) _notice(p, 'workspaceProfileLoadFailed'.tr, Icons.warning_amber_rounded),
          if (AccountV2.strict && _legacy?.access != null)
            _notice(p, profileText('Hồ sơ cũ cần được chuyển sang tài khoản trường mới. Bạn có thể gửi yêu cầu tham gia trường bên dưới.',
              'Your legacy profile needs migration to the new school workspace. You can request school membership below.'),
              Icons.info_outline),
          if (access != null) ...[
            Text('workspaceExistingSchool'.tr, style: TextStyle(color: p.ink,
              fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Material(color: p.field, borderRadius: BorderRadius.circular(14),
              child: ListTile(
                onTap: _busy ? null : () => _activateLegacy(access),
                leading: Icon(Icons.school_outlined, color: p.accent),
                title: Text(_schoolName(access.schoolId), style: TextStyle(color: p.ink,
                  fontWeight: FontWeight.w700)),
                subtitle: Text((access.lecturer ? 'lecturer' : 'student').tr,
                  style: TextStyle(color: p.muted)),
                trailing: Icon(Icons.chevron_right, color: p.accent),
              )),
            const SizedBox(height: 20),
          ] else if (!(AccountV2.strict && _legacy?.access != null) && !_profileError && _requests.isEmpty && _memberships.isEmpty && !_membershipError) _notice(p,
            _legacy?.hasLegacyDocuments == true ? 'authProfileUnavailable'.tr : 'workspaceNoSchool'.tr,
            Icons.school_outlined),
          if (!verified) ...[
            const SizedBox(height: 12),
            _notice(p, 'workspaceVerifyEmail'.tr, Icons.mark_email_unread_outlined),
            TextButton(onPressed: _busy ? null : _verifyEmail,
              style: TextButton.styleFrom(foregroundColor: p.accent),
              child: Text('workspaceSendVerification'.tr)),
          ],
          if (_requestError)
            _notice(p, 'workspaceRequestLoadFailed'.tr, Icons.cloud_off_outlined),
          if (_requests.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('workspaceRequests'.tr, style: TextStyle(color: p.ink,
              fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final request in _requests) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_schoolName(request.schoolId), style: TextStyle(color: p.ink)),
              subtitle: Text('${request.requestedRole.tr} · ${_status(request)}',
                style: TextStyle(color: p.muted)),
              leading: Icon(request.status == 'approved' ? Icons.check_circle_outline : Icons.pending_actions_outlined, color: p.accent),
            ),
          ],
          if (verified && !_requestError && !_profileError) ...[
            const SizedBox(height: 20),
            Text('workspaceJoinSchool'.tr, style: TextStyle(color: p.ink,
              fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('workspaceRequestHint'.tr, style: TextStyle(color: p.muted, height: 1.4)),
            const SizedBox(height: 12),
            Form(key: _form, child: Column(children: [
              AuthSchoolField(schools: _schools, selectedId: _school,
                onChanged: (value) => setState(() => _school = value ?? '')),
              const SizedBox(height: 12),
              AuthChoiceField(label: 'selectYourRole'.tr, selected: _role,
                icon: Icons.badge_outlined,
                options: {SchoolMembershipRequest.student: 'student'.tr,
                  SchoolMembershipRequest.lecturer: 'lecturer'.tr},
                changed: (value) => setState(() => _role = value ?? SchoolMembershipRequest.student)),
            ])),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _busy || _schools.isEmpty ? null : _requestMembership,
              style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52)),
              child: Text('workspaceSubmitRequest'.tr),
            ),
            if(RestApiConfig.configured&&_role==SchoolMembershipRequest.lecturer)
              TextButton(onPressed:_busy?null:()async{
                await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>CreateIndependentClassPage(
                  uid:_user!.uid,initialSchool:_school.isEmpty?'':_schoolName(_school))));
                if(mounted)await _load();
              },child:Text('independentSchoolNotUsing'.tr)),

          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _busy ? null : _load,
            style: OutlinedButton.styleFrom(foregroundColor: p.accent,
              side: BorderSide(color: p.border), minimumSize: const Size.fromHeight(46)),
            icon: const Icon(Icons.refresh), label: Text('workspaceRefresh'.tr)),
          const SizedBox(height: 12),
          Text('developerContact'.trArgs([AppContact.email]), textAlign: TextAlign.center,
            style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      ]),
    ));
  }

  String _status(SchoolMembershipRequest request) {
    switch (request.status) {
      case SchoolMembershipRequest.pending: return 'workspacePending'.tr;
      case SchoolMembershipRequest.approved:
        return _memberships.any((m) => m.id == request.id)
            ? 'workspaceApprovedPendingActivation'.tr : 'dashboardApprovalUnverified'.tr;
      case SchoolMembershipRequest.rejected: return 'workspaceRejected'.tr;
      default: return 'workspaceUnknownStatus'.tr;
    }
  }

  Widget _notice(AuthPalette p, String message, IconData icon) => Container(
    padding: const EdgeInsets.all(13),
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(14)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: p.accent, size: 21),
      const SizedBox(width: 10),
      Expanded(child: Text(message, style: TextStyle(color: p.ink, height: 1.4))),
    ]),
  );
}
