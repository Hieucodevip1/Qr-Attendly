import 'package:qr_attendly/views/shared/PersonalExamPage.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/controllers/Shared/ThemeController.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/views/shared/PersonalScheduleDraftPage.dart';
import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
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
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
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
import 'package:qr_attendly/views/shared/AuthComponents.dart';

/// Identity, requests and trusted memberships are separate. Account V2
/// memberships enter only the new workspace; legacy access is independently verified.
class AccountWorkspace extends StatefulWidget {
  /// Optional entry intent used by the startup home route (bypasses Get.arguments).
  final WorkspaceEntryIntent? entry;
  const AccountWorkspace({super.key, this.entry});
  @override
  State<AccountWorkspace> createState() => _AccountWorkspaceState();
}

class _AccountWorkspaceState extends State<AccountWorkspace> {
  final _form = GlobalKey<FormState>();
  int _initialPasswordMinLength=ordinaryPasswordMinimum;
  bool _hideOptionalReminder=false;
  String? _passwordFeedbackKey,_verificationFeedbackKey;
  bool _verificationSuccess=false;
  String _personalDisplayName='';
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
  late final WorkspaceEntryIntent _entry;
  bool _entryHandled = false, _showSchoolManagement = false, _entrySchoolUnavailable = false;
  bool _schoolDetailsLoading = false, _identityReady = false, _autoOpening = false;
  int _loadVersion = 0;

  bool _isCurrent(String uid, int version) => mounted &&
      _loadVersion == version && FirebaseAuth.instance.currentUser?.uid == uid;

  /// Only a pending initial password that cannot be deferred blocks the home.
  bool get _passwordGateBlocking => _needsPasswordChange;

  String? _lastPreference(String uid) {
    final value = GetStorage().read(WorkspaceEntryPolicy.preferenceKey(uid));
    return value is String ? value : null;
  }

  Future<void> _remember(String uid, String preference) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    try {
      await GetStorage().write(WorkspaceEntryPolicy.preferenceKey(uid), preference);
    } catch (_) { /* Preferences are not required to enter an authorized workspace. */ }
  }

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    _entry = widget.entry ?? (arguments is WorkspaceEntryIntent
        ? arguments : const WorkspaceEntryIntent.resume());
    _showSchoolManagement = _entry.mode == WorkspaceEntryMode.school;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _schoolDetailsLoading = false;
      _identityReady = false;
      _initialPasswordMinLength=ordinaryPasswordMinimum;
      _passwordFeedbackKey=null;
      _verificationFeedbackKey=null;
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
      _user = null;_personalDisplayName='';
    });
    final auth = FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    var profileError = false, identityReady = false;
    User? user;
    var membershipError = false, schoolApiWarning = false;
    String accountStatus='active';
    var memberships = <SchoolMembership>[];
    var initialPasswordMinLength=ordinaryPasswordMinimum;
    var personalDisplayName='';
    var needsPasswordChange=false,initialPasswordPending=false,canDeferPassword=false,profileGateUnavailable=false,onboardingComplete=false;
    try {
      if (uid != null) {
        final original = auth.currentUser;
        user = original;
        if (original == null || original.uid != uid) return;
        try {
          final wasVerified = original.emailVerified;
          await original.reload();
          final refreshed = auth.currentUser;
          if (!_isCurrent(uid, version) || refreshed == null || refreshed.uid != uid) return;
          user = refreshed;
          // A newly verified email needs the updated token before any
          // authenticated reads or shared workspace actions.
          if (!wasVerified && refreshed.emailVerified) {
            await refreshed.getIdToken(true);
            if (!_isCurrent(uid, version)) return;
          }
          identityReady = true;
          if(refreshed.emailVerified&&RestApiConfig.configured){
            try{
              final client=attendanceClient(uid);
              try{
                final result=await client.accountLifecycle('status');
                requireAttendanceAccount(uid);
                if(result['uid']==uid&&result['status'] is String)accountStatus=result['status'] as String;
              }finally{client.close();}
            }catch(_){/* API and rules still enforce restrictions. */}
          }
          if (!_isCurrent(uid, version)) return;
          if(accountStatus=='active'&&refreshed.emailVerified&&RestApiConfig.configured){
            final client=attendanceClient(uid);
            try{
              var profile=await client.profile();requireAttendanceAccount(uid);
              // Obtain the actual server-side demo deferral before any protected
              // membership read. The reminder itself never grants access.
              if (profile['mustChangePassword']==true &&
                  RestApiConfig.localDemo && profile['canDeferPassword']==true &&
                  _entry.mode!=WorkspaceEntryMode.personal && !_entryHandled) {
                try {
                  final result=await client.deferInitialDemoPassword();
                  requireAttendanceAccount(uid);
                  if (result['deferred']==true) {
                    profile=await client.profile();requireAttendanceAccount(uid);
                  }
                } catch (_) { /* Keep the mandatory password screen on failure. */ }
              }
              initialPasswordMinLength=demoInitialPasswordMinimum(profile['initialPasswordMinLength'],localDemo:RestApiConfig.localDemo);
              needsPasswordChange=profile['mustChangePassword']==true;
              initialPasswordPending=profile['initialPasswordPending']==true;
              canDeferPassword=RestApiConfig.localDemo&&profile['canDeferPassword']==true;
              final personal=profile['personal'];
              onboardingComplete=personal is Map&&personal['onboardingComplete']==true;
              if(personal is Map&&personal['displayName'] is String)personalDisplayName=(personal['displayName'] as String).trim();
            }catch(_){
              // A K46 account must not bypass its initial password gate when
              // the API is unavailable. Existing non-demo users stay usable.
              profileGateUnavailable=RestApiConfig.localDemo&&uid.startsWith('demo-k46-');
            }finally{client.close();}
          }
          if (!_isCurrent(uid, version)) return;
          if(needsPasswordChange||profileGateUnavailable)return;
        } catch (_) {
          profileError = true;
        }
        if (!_isCurrent(uid, version) || !identityReady || accountStatus!='active') return;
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
            if (!_isCurrent(uid, version)) return;
            memberships = await SchoolMembershipService.listMine(uid).timeout(const Duration(seconds: 12));
          } catch (_) {
            membershipError = true;
          }
        }
      }
    } finally {
      if (mounted && _loadVersion == version) {
        if (auth.currentUser?.uid != uid) {
          setState(() { _user = null; _loading = false; });
        } else {
          setState(() {
            _user = user;
            _memberships = memberships;
            _membershipError = membershipError;
            _schoolApiWarning = schoolApiWarning;
            _accountStatus=accountStatus;
            _initialPasswordMinLength=initialPasswordMinLength;
            _hideOptionalReminder=uid!=null&&GetStorage().read(passwordReminderKey(uid))==false;
            _needsPasswordChange=needsPasswordChange;_initialPasswordPending=initialPasswordPending;_canDeferPassword=canDeferPassword;_profileGateUnavailable=profileGateUnavailable;_onboardingComplete=onboardingComplete;
            _profileError = profileError;
            _identityReady = identityReady;_personalDisplayName=personalDisplayName;
            _loading = false;
          });
          if (uid != null && identityReady && !needsPasswordChange &&
              !profileGateUnavailable && accountStatus == 'active') {
            if (user?.emailVerified == true) _loadSchoolDetails(uid, version);
            _scheduleEntry();
          }
        }
      }
    }
  }

  /// Catalogue and membership requests are optional management information.
  /// Neither can hold a verified school dashboard or personal workspace hostage.
  Future<void> _loadSchoolDetails(String uid, int version) async {
    if (!_isCurrent(uid, version)) return;
    setState(() => _schoolDetailsLoading = true);
    var failed = false, legacyFailed = false;
    LegacyAccountLookup? legacy;
    var schools = <SchoolInfo>[];
    var requests = <SchoolMembershipRequest>[];
    await Future.wait<void>([
      () async {
        try { schools = await OrgService.fetchSchools(); }
        catch (_) { failed = true; }
      }(),
      () async {
        try { requests = await MembershipRequestService.listMine().timeout(const Duration(seconds: 12)); }
        catch (_) { failed = true; }
      }(),
      () async {
        try { legacy = await LegacyAccountService.inspectCurrentUser().timeout(const Duration(seconds: 12)); }
        catch (_) { legacyFailed = true; }
      }(),
    ]);
    if (!_isCurrent(uid, version)) return;
    setState(() {
      _schools = schools;
      _requests = requests;
      _legacy = legacy;
      _profileError = legacyFailed;
      _requestError = failed;
      _schoolDetailsLoading = false;
      if (!_schools.any((school) => school.id == _school)) _school = '';
    });
  }

  void _scheduleEntry() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _entryHandled || _busy || _loading || !_identityReady ||
          _passwordGateBlocking || _profileGateUnavailable ||
          _accountStatus != 'active') return;
      final uid = _user?.uid;
      if (uid == null || FirebaseAuth.instance.currentUser?.uid != uid ||
          ModalRoute.of(context)?.isCurrent != true) return;
      final last = _lastPreference(uid);
      if (_entry.mode == WorkspaceEntryMode.personal) {
        if (_user?.emailVerified != true || _membershipError) return;
        final home = WorkspaceEntryPolicy.personalHome(
          emailVerified: true, memberships: _memberships, lastMembershipId: last,
        );
        _entryHandled = true;
        if (home != null) {
          _openMembership(home, automatic: true);
        } else {
          if (_memberships.isEmpty) { _tryManagementHome(uid, last); }
          else { _remember(uid, WorkspaceEntryPolicy.personalPreference); }
        }
        return;
      }
      if (_user?.emailVerified != true || _membershipError) return;
      final target = WorkspaceEntryPolicy.preferred(
        intent: _entry, emailVerified: true, memberships: _memberships,
        lastMembershipId: last,
      );
      _entryHandled = true;
      if (target != null) {
        _openMembership(target, automatic: true);
      } else if (_memberships.isEmpty || _entry.mode == WorkspaceEntryMode.school) {
        _tryManagementHome(uid, last);
      } else if (last != WorkspaceEntryPolicy.personalPreference &&
           _memberships.any((m) => !m.independent)) {
        setState(() {
          _showSchoolManagement = true;
          _entrySchoolUnavailable = _entry.mode == WorkspaceEntryMode.school &&
              !_memberships.any((m) => !m.independent && m.schoolId == _entry.schoolId);
        });
      }
    });
  }

  Future<void> _tryManagementHome(String uid, String? last) async {
    if (_busy || !mounted || FirebaseAuth.instance.currentUser?.uid!=uid) return;
    // Do not silently override a chosen personal/academic scope or choose
    // between multiple management grants. All grants are read from the server.
    if (_entry.mode==WorkspaceEntryMode.resume &&
        last==WorkspaceEntryPolicy.personalPreference) return;
    setState(() { _busy=true; _autoOpening=true; });
    try {
      final target=await preferredManagementHome(uid,
        schoolId:_entry.mode==WorkspaceEntryMode.school?_entry.schoolId:null).timeout(const Duration(seconds:12));
      if (!mounted || FirebaseAuth.instance.currentUser?.uid!=uid) return;
      if (target!=null) {
        await openVerifiedManagementHome(context,uid:uid,target:target);
      } else if (_entry.mode==WorkspaceEntryMode.school) {
        setState(() { _showSchoolManagement=true; _entrySchoolUnavailable=!_memberships.any((m)=>!m.independent && m.schoolId==_entry.schoolId); });
      } else if (_entry.mode==WorkspaceEntryMode.personal) {
        await _remember(uid, WorkspaceEntryPolicy.personalPreference);
      }
    } catch (_) {
      if (mounted && _entry.mode==WorkspaceEntryMode.school)
        setState(() { _showSchoolManagement=true; _entrySchoolUnavailable=!_memberships.any((m)=>!m.independent && m.schoolId==_entry.schoolId); });
    } finally {
      if (mounted) setState(() { _busy=false; _autoOpening=false; });
    }
  }

  Future<void> _deferPassword() async {
    final uid=_user?.uid;
    if(_busy||!RestApiConfig.localDemo||!_canDeferPassword||uid==null)return;
    setState((){_busy=true;_passwordFeedbackKey=null;});
    final client=attendanceClient(uid);
    try{
      final result=await client.deferInitialDemoPassword();
      requireAttendanceAccount(uid);
      if(result['deferred']!=true)throw StateError('Password deferral unavailable');
      // Preference is optional, and only saved after actual server deferral.
      try{await GetStorage().write(passwordReminderKey(uid),!_hideOptionalReminder);}catch(_){}
      if(mounted)await _load();
    }on QrApiException catch(error){
      if(mounted)setState(()=>_passwordFeedbackKey=error.code=='RECENT_LOGIN_REQUIRED'
        ?'authDeferRecentLogin':'workspaceActionFailed');
    }catch(_){
      if(mounted)setState(()=>_passwordFeedbackKey='workspaceActionFailed');
    }finally{
      client.close();
      if(mounted){setState(()=>_busy=false);_scheduleEntry();}
    }
  }

  String _schoolName(String id) {
    for (final s in _schools) {
      if (s.id == id) return s.name;
    }
    return id;
  }

  Future<void> _openMembership(SchoolMembership selected, {bool automatic = false}) async {
    if (_busy || _loading || !_identityReady || _membershipError ||
        _passwordGateBlocking || _profileGateUnavailable || _accountStatus != 'active' ||
        _user?.emailVerified != true) return;
    final uid = _user!.uid;
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    _entryHandled = true;
    setState(() { _busy = true; _autoOpening = automatic; _entrySchoolUnavailable = false; });
    try {
      final showPasswordNotice = _initialPasswordPending && RestApiConfig.localDemo &&
          !_hideOptionalReminder && _entry.mode != WorkspaceEntryMode.personal && !selected.independent;
      final verified = await SchoolMembershipService.verify(uid, selected).timeout(const Duration(seconds: 15));
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      final grant = verified.grant;
      if (!grant.independent) await _remember(uid, grant.id);
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      final user = FirebaseAuth.instance.currentUser;
      final signOut = await Navigator.of(context).push<Object>(MaterialPageRoute(builder: (routeContext) =>
        SchoolDashboard(membership: grant, schoolName: verified.schoolName, accountUid: uid,
          displayName: _personalDisplayName.isNotEmpty?_personalDisplayName:user?.displayName ?? '', email: user?.email ?? '',
          initialPasswordNotice: showPasswordNotice,
          initialPasswordMinLength: _initialPasswordMinLength,
          onSwitchSchool: () { Navigator.of(routeContext).pop(false); },
          onSelectMembership:(member){Navigator.of(routeContext).pop(member);},
          onDisplayNameChanged:(name){if(mounted&&FirebaseAuth.instance.currentUser?.uid==uid)_personalDisplayName=name;},
          onSignOut: () { Navigator.of(routeContext).pop(true); })));
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      if (signOut == true) {
        setState(() { _busy = false; _autoOpening = false; });
        await _signOut();
        return;
      }
      if (signOut is SchoolMembership) {
        setState(() { _busy = false; _autoOpening = false; });
        // Recheck the selected grant before opening any different scope.
        await _openMembership(signOut);
        return;
      }
      await _remember(uid, WorkspaceEntryPolicy.personalPreference);
      if (mounted && FirebaseAuth.instance.currentUser?.uid == uid) {
        setState(() => _showSchoolManagement = true);
        await _load();
      }
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'dashboardMembershipUnavailable'.tr, Colors.red);
    } finally {
      if (mounted) setState(() { _busy = false; _autoOpening = false; });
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
      setState((){_verificationFeedbackKey='workspaceVerifyWait';_verificationSuccess=false;});
      return;
    }
    setState((){_busy=true;_verificationFeedbackKey=null;});
    try {
      final current = FirebaseAuth.instance.currentUser;
      if (current == null || current.uid != _user!.uid) throw StateError('Account changed.');
      await current.sendEmailVerification();
      _lastVerificationSent = DateTime.now();
      if (mounted && FirebaseAuth.instance.currentUser?.uid==current.uid)
        setState((){_verificationFeedbackKey='workspaceVerificationSent';_verificationSuccess=true;});
    }on FirebaseAuthException catch(error){
      if(mounted)setState((){_verificationFeedbackKey=authFailureMessageKey(error.code,localDemo:RestApiConfig.localDemo);_verificationSuccess=false;});
    } catch (_) {
      if (mounted)setState((){_verificationFeedbackKey='workspaceActionFailed';_verificationSuccess=false;});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestMembership() async {
    if (_busy || !_identityReady || _schoolDetailsLoading || _requestError || _profileError || _user?.emailVerified != true ||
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

  Future<void> _confirmSignOut() async {
    if(_busy)return;
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('signOut'.tr),content:Text('signOutConfirm'.tr),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('signOut'.tr)),
      ],
    ));
    if(mounted&&accepted==true)await _signOut();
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
      Get.offAllNamed('/AccountType');
    } catch (_) {
      if (mounted) showAlert('errorTitle'.tr, 'workspaceActionFailed'.tr, Colors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshWorkspace()async{
    if(_loading||_busy||_schoolDetailsLoading||_autoOpening)return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final verified = _identityReady && _user?.emailVerified == true;
    final access = AccountV2.strict ? null : _legacy?.access;
    final official=_memberships.where((m)=>!m.independent).toList();
    final independent=_memberships.where((m)=>m.independent).toList()
      ..sort((a,b)=>b.independentTerm!.startAt.compareTo(a.independentTerm!.startAt));
    final years=independent.map((m)=>m.independentTerm!.academicYear).toSet().toList()..sort((a,b)=>b.compareTo(a));
    final year=years.contains(_independentYear)?_independentYear:'';
    final filtered=independent.where((m)=>(year.isEmpty||m.independentTerm!.academicYear==year)&&
      (_independentSemester.isEmpty||m.independentTerm!.semester==_independentSemester)).toList();
    return PopScope(canPop: !_busy, child: AuthShell(
      showBack: false,workspace:true,flatWorkspace:true,onRefresh:_refreshWorkspace,
      trailing: IconButton(
        onPressed: _busy || _loading ? null : _confirmSignOut,
        tooltip: 'signOut'.tr,
        icon: Icon(Icons.logout_rounded, color: p.accent),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_showSchoolManagement?profileText('Trường và lớp của tôi','My schools and classes'):'workspacePersonalTitle'.tr,
          style:TextStyle(color:p.ink,fontSize:V2Design.headingSize,fontWeight:FontWeight.w700,letterSpacing:-.5)),
        const SizedBox(height: 8),
        if (_loading || _autoOpening)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (_user == null) ...[
          Text('workspaceSignInFirst'.tr, style: TextStyle(color: p.muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => Get.offAllNamed('/AccountSignIn'), child: Text('signIn'.tr)),
        ] else if (!_identityReady) ...[
          _notice(p, 'workspaceIdentityUnavailable'.tr, Icons.cloud_off_outlined),
          OutlinedButton(onPressed: _busy ? null : _load, child: Text('workspaceRefresh'.tr)),
        ] else if(_passwordGateBlocking||_profileGateUnavailable)...[
          Text(_needsPasswordChange?(_canDeferPassword
            ?profileText('Bạn đang dùng mật khẩu mặc định. Nên đổi để bảo vệ tài khoản. Bạn có thể thiết lập sau trong phiên demo này.','You are using the initial password. Change it to secure your account or defer for this demo session.')
            :profileText('Bạn cần đổi mật khẩu ban đầu trước khi tiếp tục.','Change the initial password before continuing.')):
            profileText('Chưa kiểm tra được trạng thái mật khẩu.','Unable to verify password status.')),
          if(_needsPasswordChange)FilledButton(onPressed:_busy?null:()async{
            await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:_user!.uid,minimumLength:_initialPasswordMinLength)));
            if(mounted)await _load();
          },
            child:Text(profileText('Đổi mật khẩu ngay','Change password now'))),
          if(_needsPasswordChange&&_canDeferPassword)...[
            CheckboxListTile(contentPadding:EdgeInsets.zero,
              value:_hideOptionalReminder,onChanged:_busy?null:(value)=>setState(()=>_hideOptionalReminder=value==true),
              title:Text('authHideOptionalReminder'.tr),subtitle:Text('authReminderLimit'.tr)),
            OutlinedButton(key:const Key('defer-initial-demo-password'),onPressed:_busy?null:_deferPassword,
              child:Text(profileText('Thiết lập sau','Set up later'))),
          ],
          if(_passwordFeedbackKey!=null)
            AuthInlineFeedback(message:_passwordFeedbackKey!.tr,
              onDismiss:()=>setState(()=>_passwordFeedbackKey=null)),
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
          if(!(_user!.email??'').toLowerCase().endsWith('@example.test'))
            Text(_user!.email ?? '', style: TextStyle(color: p.muted)),
          if(_initialPasswordPending&&RestApiConfig.localDemo&&!_hideOptionalReminder)
            Text(profileText('Bạn vẫn dùng mật khẩu ban đầu của demo.','You still use the initial demo password.')),
          if(_initialPasswordPending&&RestApiConfig.localDemo)
            OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push<void>(
              MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:_user!.uid,minimumLength:_initialPasswordMinLength))),
              icon:const Icon(Icons.lock_outline),label:Text(profileText('Đổi mật khẩu mặc định','Change initial password'))),
          const SizedBox(height: 20),
          if (_entrySchoolUnavailable)
            _notice(p, 'workspaceSelectedSchoolUnavailable'.tr, Icons.info_outline),
          if (_membershipError)
            _notice(p, 'dashboardMembershipUnavailable'.tr, Icons.cloud_off_outlined),
          if (verified && official.isNotEmpty) ...[
            Text('dashboardMySchools'.tr, style: TextStyle(color: p.ink,
              fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final member in official) Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: V2Panel(padding:EdgeInsets.zero,child:ListTile(
                  key: ValueKey('membership-${member.id}'),
                  onTap: _busy ? null : () => _openMembership(member),
                  leading:const V2IconBox(icon:Icons.school_outlined,size:44),
                  title: Text(_schoolName(member.schoolId), style: TextStyle(color: p.ink,
                    fontWeight: FontWeight.w700)),
                  subtitle:Padding(padding:const EdgeInsets.only(top:5),child:Wrap(spacing:5,runSpacing:3,
                    crossAxisAlignment:WrapCrossAlignment.center,children:[
                      Text(member.role.tr,style:TextStyle(color:p.muted,fontSize:12)),
                      V2Badge(label:'dashboardActive'.tr,color:V2Design.of(context).success),
                    ])),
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
                Padding(padding:const EdgeInsets.only(bottom:8),child:V2Panel(padding:EdgeInsets.zero,child:
                ListTile(key:ValueKey('membership-${member.id}'),
                  onTap:_busy?null:()=>_openMembership(member),leading:Icon(archived?Icons.history:Icons.class_outlined,color:p.accent),
                  title:Text(member.independentTerm!.title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700)),
                  subtitle:Text([
                    if(member.independentTerm!.schoolName.isNotEmpty)member.independentTerm!.schoolName,
                    member.independentTerm!.sectionCode,
                    '${member.independentTerm!.academicYear} · ${'ttSemester'.tr} ${member.independentTerm!.semester}',
                    member.role.tr,
                  ].join(' · '),style:TextStyle(color:p.muted)),
                  trailing:Icon(Icons.chevron_right,color:p.accent)))),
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
          OutlinedButton.icon(
            key: const Key('workspace-personal-drafts'),
            onPressed: _busy ? null : () {
              final uid = _user!.uid;
              if (FirebaseAuth.instance.currentUser?.uid != uid) return;
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => PersonalScheduleDraftPage(uid: uid)));
            },
            icon: const Icon(Icons.event_note_outlined),
            label: Text('personalDraftTitle'.tr),
          ),
          const SizedBox(height: 12),
          if (verified) ...[
            if(RestApiConfig.configured)...[
              OutlinedButton.icon(onPressed:_busy?null:()async{
                await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>UserProfilePage(uid:_user!.uid)));
                if(mounted)await _load();
              },icon:const Icon(Icons.person_outline),label:Text(profileText('Thông tin cá nhân','Personal profile'))),
              if(!_onboardingComplete)...[
                Text(profileText('Bạn có thể bổ sung hồ sơ cá nhân ngay hoặc thiết lập sau.','Complete your personal profile now or later.')),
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
            const SizedBox(height: 16),
          ],
          if (_schoolApiWarning && verified)
            _notice(p, 'schoolApiClaimPartial'.tr, Icons.sync_problem_outlined),
          if(verified&&RestApiConfig.configured)OutlinedButton.icon(
            key:const Key('personal-exams'),onPressed:_busy?null:()=>Navigator.of(context).push<void>(
              MaterialPageRoute(builder:(_)=>PersonalExamPage(uid:_user!.uid))),
            icon:const Icon(Icons.event_note_outlined),label:Text(personalExamTitle)),
          if(verified&&RestApiConfig.configured&&_memberships.any((m)=>m.lecturer))...[
            FilledButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(
              builder:(_)=>TeachingSchedulePage(uid:_user!.uid))),
              icon:const Icon(Icons.calendar_month_outlined),label:Text('teachingScheduleTitle'.tr)),
            const SizedBox(height:16),
          ],
          if (verified) ...[
            OutlinedButton.icon(
              key: const Key('workspace-school-management'),
              onPressed: _busy ? null : () => setState(() => _showSchoolManagement = !_showSchoolManagement),
              icon: Icon(_showSchoolManagement ? Icons.expand_less : Icons.school_outlined),
              label: Text('workspaceManageSchools'.tr),
            ),
          ],
          if (_showSchoolManagement && verified) ...[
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
            if (_schoolDetailsLoading)
              const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())),
          ],
          if (_profileError && _showSchoolManagement) _notice(p, 'workspaceProfileLoadFailed'.tr, Icons.warning_amber_rounded),
          if (AccountV2.strict && _legacy?.access != null)
            _notice(p, profileText('Hồ sơ cũ cần được chuyển sang tài khoản trường mới. Mở mục quản lý trường để gửi yêu cầu tham gia.',
              'Your legacy profile needs migration. Open school management to request membership.'),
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
          ] else if (verified && !_schoolDetailsLoading && !(AccountV2.strict && _legacy?.access != null) && !_profileError && _requests.isEmpty && _memberships.isEmpty && !_membershipError) _notice(p,
            _legacy?.hasLegacyDocuments == true ? 'authProfileUnavailable'.tr : 'workspaceNoSchool'.tr,
            Icons.school_outlined),
          if (!verified) ...[
            const SizedBox(height: 12),
            _notice(p, 'workspaceVerifyEmail'.tr, Icons.mark_email_unread_outlined),
            TextButton(onPressed: _busy ? null : _verifyEmail,
              style: TextButton.styleFrom(foregroundColor: p.accent),
              child: Text('workspaceSendVerification'.tr)),
            if(_verificationFeedbackKey!=null)
              AuthInlineFeedback(message:_verificationFeedbackKey!.tr,success:_verificationSuccess,
                onDismiss:()=>setState(()=>_verificationFeedbackKey=null)),
            OutlinedButton(onPressed: _busy ? null : _load,
              child: Text('workspaceVerifiedRefresh'.tr)),
          ],
          if (_showSchoolManagement && verified && _requestError)
            _notice(p, 'workspaceRequestLoadFailed'.tr, Icons.cloud_off_outlined),
          if (_showSchoolManagement && verified && _requests.isNotEmpty) ...[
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
          if (_showSchoolManagement && verified && !_schoolDetailsLoading && !_requestError && !_profileError) ...[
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
          ExpansionTile(
            key: const Key('workspace-personal-settings'),
            tilePadding: EdgeInsets.zero,
            leading: Icon(Icons.settings_outlined, color: p.accent),
            title: Text('workspacePreferences'.tr),
            children: [
              if (Get.isRegistered<LocaleController>())
                Obx(() => ListTile(
                  title: Text('language'.tr),
                  trailing: Text(Get.find<LocaleController>().currentLanguageName),
                  onTap: _busy ? null : Get.find<LocaleController>().toggleLocale,
                )),
              if (Get.isRegistered<ThemeController>())
                Obx(() => SwitchListTile(
                  title: Text('theme'.tr),
                  value: Get.find<ThemeController>().isDarkMode.value,
                  onChanged: _busy ? null : (_) => Get.find<ThemeController>().toggleTheme(),
                )),
              if (!StagingConfig.enabled) ListTile(
                leading: const Icon(Icons.help_outline),
                title: Text('onboardingTitle'.tr),
                onTap: _busy ? null : () => Get.to(() => const OnboardingHelpPage()),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text('about'.tr),
                onTap: _busy ? null : () => Get.toNamed('/About'),
              ),
            ],
          ),
          if(MediaQuery.sizeOf(context).width>=700)OutlinedButton.icon(onPressed: _busy ? null : _refreshWorkspace,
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
