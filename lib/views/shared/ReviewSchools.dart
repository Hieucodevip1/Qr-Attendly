import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/V2SchoolOverview.dart';
import 'package:qr_attendly/views/shared/QiriBubble.dart';
import 'package:qr_attendly/views/shared/V2ManagementInboxPage.dart';
import 'package:qr_attendly/views/shared/ExamCalendarPage.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/PortalAssistantPage.dart';
import 'package:qr_attendly/views/shared/SchoolAnnouncementsPage.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/views/shared/TimetableReviewPage.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/V2AccountSettingsPages.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/services/ReviewDecisionResult.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/SchoolRegistrationPage.dart';
import 'package:qr_attendly/views/shared/SchoolTimetableAdmin.dart';
import 'package:qr_attendly/views/shared/SchoolApiSyncPage.dart';
import 'package:qr_attendly/views/shared/AccountManagementPages.dart';
import 'package:qr_attendly/views/shared/OperationsStatusPage.dart';
import 'package:qr_attendly/views/shared/PlatformAdminPages.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/views/shared/SchoolAttendanceMonitorPage.dart';
import 'package:qr_attendly/views/shared/SchoolCourseDirectoryPage.dart';
import 'package:qr_attendly/views/shared/UserProfilePage.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/LessonChangePages.dart';
import 'package:qr_attendly/config/rest_api.dart';

typedef RequestDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

class _ReviewAccess {
  final bool platform;
  final List<String> schools;
  const _ReviewAccess(this.platform, this.schools);
}

Future<_ReviewAccess> _readManagementAccess(String uid) async {
    final db = FirebaseFirestore.instance;
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw StateError('Account changed.');
    final override = await db.collection('admins').doc(uid)
        .get(const GetOptions(source: Source.server));
    final grants = await db.collection('users').doc(uid).collection('school_admins')
        .get(const GetOptions(source: Source.server));
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw StateError('Account changed.');
    final data = override.data();
    final platform = data?['role'] == 'platform_admin';
    final school = data?['schoolId'];
    final schools = <String>{
      if (!AccountV2.strict && data?['role'] == 'admin' && school is String && school.isNotEmpty) school,
      for (final doc in grants.docs)
        if (doc.data()['role'] == 'school_admin' && doc.data()['status'] == 'active'
            && doc.data()['schoolId'] == doc.id) doc.id,
    }.toList()..sort();
    return _ReviewAccess(platform, schools);
  }

/// A navigation target, not a grant. The server is checked again on entry.
class ManagementHomeTarget {
  final String? schoolId;
  const ManagementHomeTarget(this.schoolId);
}

Future<ManagementHomeTarget?> preferredManagementHome(String uid,{String? schoolId}) async {
  final access=await _readManagementAccess(uid);
  if (schoolId!=null) {
    if (access.schools.contains(schoolId)) return ManagementHomeTarget(schoolId);
    if(access.platform&&access.schools.isEmpty)return const ManagementHomeTarget(null);
    return null;
  }
  if (access.platform && access.schools.isEmpty) return const ManagementHomeTarget(null);
  if (!access.platform && access.schools.length==1) return ManagementHomeTarget(access.schools.single);
  return null;
}

Future<void> openVerifiedManagementHome(BuildContext context,{required String uid,required ManagementHomeTarget target}) async {
  final access=await _readManagementAccess(uid);
  final id=target.schoolId;
  if (id==null?!access.platform:!access.schools.contains(id)) throw StateError('Management grant changed.');
  String? name;
  if (id!=null) {
    final doc=await FirebaseFirestore.instance.collection('schools').doc(id).get(const GetOptions(source:Source.server));
    if (!doc.exists || doc.data()?['status']=='provisioning') throw StateError('School unavailable.');
    name=doc.data()?['name'] as String?;
  }
  if (!context.mounted || FirebaseAuth.instance.currentUser?.uid!=uid ||
      FirebaseAuth.instance.currentUser?.emailVerified!=true) return;
  await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
    ManagementWorkspace(uid:uid,schoolId:id,schoolName:name??id)));
}

class ReviewEntry extends StatefulWidget {
  final String uid;
  final Map<String, String> schoolNames;
  const ReviewEntry({super.key, required this.uid, this.schoolNames = const {}});
  @override
  State<ReviewEntry> createState() => _ReviewEntryState();
}

class _ReviewEntryState extends State<ReviewEntry> {
  late Future<_ReviewAccess> permission = _load();
  bool _openingWorkspace = false;

  Future<_ReviewAccess> _load() => _readManagementAccess(widget.uid);

  Future<void> _openWorkspace(String? school) async {
    if (_openingWorkspace) return;
    setState(() => _openingWorkspace = true);
    try {
      // Recheck the server grant at entry, never infer a role from the UI.
      final access = await _load();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != widget.uid) return;
      if (school == null ? !access.platform : !access.schools.contains(school)) {
        throw StateError('Management grant changed.');
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
        ManagementWorkspace(uid: widget.uid, schoolId: school,
          schoolName: school == null ? null : widget.schoolNames[school] ?? school)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('schoolAdminLoadError'.tr)));
    } finally {
      if (mounted) setState(() => _openingWorkspace = false);
    }
  }

  Widget _action(BuildContext context, IconData icon, String title, VoidCallback open,
      {String? description, bool primary = false}) =>
      WorkspaceActionCard(icon: icon, title: title, description: description,
        primary: primary, onTap: open);

  @override
  Widget build(BuildContext context) => FutureBuilder<_ReviewAccess>(
    future: permission,
    builder: (context, snapshot) {
      if (snapshot.hasError) return TextButton(
        onPressed: () => setState(() => permission = _load()),
        child: Text('schoolAdminLoadError'.tr));
      final access = snapshot.data;
      if (access == null || (!access.platform && access.schools.isEmpty)) {
        return const SizedBox.shrink();
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (access.platform) ...[
          WorkspaceScopeHeader(icon: Icons.admin_panel_settings_outlined,
            title: 'schoolPlatformManagement'.tr,
            scope: profileText('Phạm vi toàn hệ thống', 'Platform-wide scope')),
          const SizedBox(height: 10),
          FilledButton.icon(key: const Key('open-platform-v2'),
            onPressed: _openingWorkspace ? null : () => _openWorkspace(null), icon: const Icon(Icons.dashboard_outlined),
            label: Text(profileText('Mở không gian quản trị','Open management workspace'))),
          const SizedBox(height: 14),
          WorkspaceActionSection(title: profileText('Vận hành hệ thống', 'System operations'), children: [
            if(RestApiConfig.configured)_action(context,Icons.monitor_heart_outlined,'operationsTitle'.tr,
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>OperationsStatusPage(uid:widget.uid))),
              description:profileText('Tình trạng dịch vụ và đồng bộ.', 'Service and sync health.'),primary:true),
            if(RestApiConfig.configured)_action(context,Icons.bar_chart_rounded,'analyticsPlatform'.tr,
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PlatformAnalyticsPage(uid:widget.uid)))),
            if(RestApiConfig.configured)_action(context,Icons.support_agent_rounded,portalAssistantTitle,
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PortalAssistantPage(uid:widget.uid,platform:true)))),
          ]),
          if (RestApiConfig.configured) const SizedBox(height: 16),
          WorkspaceActionSection(title: profileText('Tài khoản và trường', 'Accounts and schools'), children: [
            if(RestApiConfig.configured)_action(context,Icons.manage_accounts_outlined,'platformAccountsTitle'.tr,
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PlatformAccountsPage(uid:widget.uid)))),
            _action(context, Icons.account_balance_outlined, 'schoolRegistrationReview'.tr,
              () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => SchoolRegistrationReview(reviewer: widget.uid)))),
            _action(context, Icons.fact_check_outlined, 'reviewSchools'.tr,
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _ReviewSchools()))),
          ]),
        ],
        for (final school in access.schools) ...[
          const SizedBox(height: 20),
          WorkspaceScopeHeader(icon: Icons.school_outlined,
            title: widget.schoolNames[school] ?? school,
            scope: 'schoolAdminManagement'.tr),
          const SizedBox(height: 10),
          FilledButton.icon(key: ValueKey('open-school-v2-$school'),
            onPressed: _openingWorkspace ? null : () => _openWorkspace(school), icon: const Icon(Icons.dashboard_outlined),
            label: Text(profileText('Mở không gian nhà trường','Open school workspace'))),
          const SizedBox(height: 14),
          WorkspaceActionSection(title: profileText('Nhân sự và lớp học', 'People and classes'), children: [
            if(RestApiConfig.configured)_action(context,Icons.groups_outlined,'schoolMembersTitle'.tr,
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolMembersPage(
                uid:widget.uid,schoolId:school,schoolName:widget.schoolNames[school]??school))),
              description: profileText('Thành viên và nhật ký thay đổi.', 'Members and change history.'), primary:true),
            _action(context, Icons.fact_check_outlined, 'reviewSchools'.tr,
              () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => _ReviewSchools(school: school)))),
            _action(context, Icons.calendar_month_outlined, 'ttAdmin'.tr,
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
                SchoolTimetableAdmin(uid: widget.uid, schoolId: school, schoolName: widget.schoolNames[school] ?? school)))),
            if(RestApiConfig.configured)_action(context,Icons.warning_amber,profileText('Lịch cần kiểm tra','Schedule review'),
              ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TimetableReviewPage(uid:widget.uid,schoolId:school,role:'school_admin')))),
          ]),
          if (RestApiConfig.configured) ...[
            const SizedBox(height: 16),
            WorkspaceActionSection(title: profileText('Thông báo và báo cáo', 'Communication and reporting'), children: [
              _action(context,Icons.event_note_outlined,examCalendarTitle,
                ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>ExamCalendarPage(
                  uid:widget.uid,schoolId:school,role:'school_admin',schoolName:widget.schoolNames[school]??school)))),
              _action(context,Icons.campaign_outlined,announcementTitle,
                ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolAnnouncementsPage(
                  uid:widget.uid,schoolId:school,role:'school_admin',schoolName:widget.schoolNames[school]??school)))),
              _action(context,Icons.bar_chart_rounded,'analyticsTitle'.tr,
                ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AttendanceAnalyticsPage(
                  uid:widget.uid,schoolId:school,role:'school_admin',schoolName:widget.schoolNames[school]??school)))),
              _action(context,Icons.sync_rounded,'schoolApiTitle'.tr,
                ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolApiSyncPage(
                  uid:widget.uid,schoolId:school,schoolName:widget.schoolNames[school]??school)))),
              _action(context,Icons.support_agent_rounded,portalAssistantTitle,
                ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PortalAssistantPage(
                  uid:widget.uid,schoolId:school,schoolName:widget.schoolNames[school]??school)))),
            ]),
          ],
        ],
        const SizedBox(height: 18),
      ]);
    },
  );
}

/// V2 management navigation. The entry has already checked the server grant;
/// each embedded action keeps the existing authorization checks and scope.
class ManagementWorkspace extends StatefulWidget {
  final String uid;
  final String? schoolId, schoolName;
  const ManagementWorkspace({required this.uid, this.schoolId, this.schoolName});
  @override
  State<ManagementWorkspace> createState() => _ManagementWorkspaceState();
}

class _ManagementWorkspaceState extends State<ManagementWorkspace> {
  int _selected = 0;
  bool get _platform => widget.schoolId == null;
  String get _scope => widget.schoolName ?? widget.schoolId ?? profileText('Hệ thống đa trường','Multi-school platform');
  String _t(String vi, String en) => profileText(vi, en);

  bool _qiriEnabled=QiriPreferences.enabled();
  int _qiriReset=0;
  String get _roleTitle=>_platform?'Admin':_t('Đại diện trường','School representative');
  void _setQiri(bool value){setState(()=>_qiriEnabled=value);QiriPreferences.saveEnabled(value);}
  void _resetQiri(){QiriPreferences.savePosition(const Offset(1,.08));setState(()=>_qiriReset++);}
  Widget _detailNav({int selected=-1}){
    final route=ModalRoute.of(context);
    return V2RoleNavigationBar(labels:_labels,icons:_icons,selected:selected,onSelected:(v){
      if(route!=null&&mounted){Navigator.of(context).popUntil((r)=>identical(r,route));_tab(v);}
    });
  }
  Widget _assistant()=>PortalAssistantPage(uid:widget.uid,platform:_platform,
    schoolId:widget.schoolId??'',schoolName:_scope,qiriEnabled:_qiriEnabled,
    onQiriChanged:_setQiri,onResetPosition:_resetQiri,settingsNavigationBar:_detailNav(selected:4));
  void _openQiri()=>_open(_assistant());
  void _openInbox()=>_open(V2ManagementInboxPage(uid:widget.uid,scope:widget.schoolId??'platform',bottomNavigationBar:_detailNav(),settingsNavigationBar:_detailNav(selected:4)));
  WorkspaceShortcut _link(IconData i,String label,VoidCallback tap)=>WorkspaceShortcut(icon:i,title:label,onTap:tap);
  void _tab(int i)=>setState(()=>_selected=i);
  void _audit()=>_open(_platform?PlatformAuditPage(uid:widget.uid):
    LessonChangeAuditPage(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope));
  void _sync()=>_open(_platform?OperationsStatusPage(uid:widget.uid):
    SchoolApiSyncPage(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope));
  List<WorkspaceShortcut> _managementLinks({VoidCallback? close}) {
    void tab(int i){close?.call();_tab(i);}
    final school=widget.schoolId??'';
    return _platform?[
      _link(Icons.business_outlined,_t('Trường học','Schools'),()=>tab(1)),
      _link(Icons.groups_outlined,_t('Tài khoản','Accounts'),()=>tab(2)),
      _link(Icons.monitor_heart_outlined,_t('Dịch vụ','Services'),()=>tab(3)),
      _link(Icons.history,_t('Nhật ký','Audit'),_audit),
    ]:[
      _link(Icons.groups_outlined,_t('Thành viên','Members'),()=>_open(SchoolMembersPage(uid:widget.uid,schoolId:school,schoolName:_scope))),
      _link(Icons.menu_book_outlined,_t('Học phần','Courses'),()=>_open(SchoolCourseDirectoryPage(uid:widget.uid,schoolId:school,schoolName:_scope,onSchedule:()=>_open(_schoolSchedule())))),
      _link(Icons.upload_outlined,_t('Nhập dữ liệu','Import data'),()=>_open(SchoolTimetableAdmin(uid:widget.uid,schoolId:school,schoolName:_scope))),
      _link(Icons.history,_t('Nhật ký','Audit'),_audit),
    ];
  }
  List<WorkspaceShortcut> _utilityLinks()=>[
    _link(Icons.grid_view_outlined,_t('Tiện ích','Utilities'),_openUtilities),
    _link(Icons.sync,_t('Trạng thái dữ liệu','Data status'),_sync),
    _link(Icons.notifications_none,_t('Thông báo','Notifications'),_openInbox),
  ];
  void _openUtilities(){
    if(FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(ctx)=>V2UtilitiesPage(role:_roleTitle,bottomNavigationBar:_detailNav(),groups:[
      WorkspaceShortcutGroup(title:_t('Quản trị','Management'),shortcuts:_managementLinks(close:()=>Navigator.of(ctx).pop())),
      WorkspaceShortcutGroup(title:_t('Hỗ trợ','Support'),shortcuts:[
        _link(Icons.help_outline,_t('Hướng dẫn','Guide'),()=>_open(const V2SupportPage())),
        _link(Icons.chat_bubble_outline,_t('Góp ý','Feedback'),()=>_open(const V2SupportPage())),
        _link(Icons.sync,_t('Trạng thái dữ liệu','Data status'),_sync),
      ]),
    ])));
  }

  Future<void> _open(Widget page) async {
    if (FirebaseAuth.instance.currentUser?.uid != widget.uid) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }

  WorkspaceActionCard _card(IconData icon, String label, Widget page,
      {String? description, bool primary = false}) => WorkspaceActionCard(
    icon: icon, title: label, description: description, primary: primary,
    onTap: () => _open(page));

  List<Widget> _platformPage(int page) {
    switch (page) {
      case 1: return [
        _card(Icons.account_balance_outlined, 'schoolRegistrationReview'.tr,
          SchoolRegistrationReview(reviewer: widget.uid), primary: true),
        _card(Icons.fact_check_outlined, 'reviewSchools'.tr, const _ReviewSchools()),
      ];
      case 2: return [
        if (RestApiConfig.configured)
          _card(Icons.manage_accounts_outlined, 'platformAccountsTitle'.tr,
            PlatformAccountsPage(uid: widget.uid), primary: true),
      ];
      case 3: return [
        if (RestApiConfig.configured) ...[
          _card(Icons.monitor_heart_outlined, 'operationsTitle'.tr,
            OperationsStatusPage(uid: widget.uid), primary: true),
          _card(Icons.bar_chart_rounded, 'analyticsPlatform'.tr, PlatformAnalyticsPage(uid: widget.uid)),
          _card(Icons.support_agent_rounded, portalAssistantTitle,
            PortalAssistantPage(uid: widget.uid, platform: true)),
        ],
      ];
      default: return [];
    }
  }

  Widget _schoolSchedule() => SchoolAttendanceMonitorPage(uid:widget.uid,schoolId:widget.schoolId!,
    schoolName:_scope,scheduleMode:true);
  Widget _schoolDataTools() {
    final school=widget.schoolId!, name=_scope;
    return WorkspaceShortcutGroup(title:_t('Dữ liệu học vụ','Academic data'),shortcuts:[
      if(RestApiConfig.configured)...[
        WorkspaceShortcut(icon:Icons.groups_outlined,title:_t('Thành viên','Members'),
          onTap:()=>_open(SchoolMembersPage(uid:widget.uid,schoolId:school,schoolName:name))),
        WorkspaceShortcut(icon:Icons.menu_book_outlined,title:_t('Học phần','Courses'),
          onTap:()=>_open(SchoolCourseDirectoryPage(uid:widget.uid,schoolId:school,schoolName:name,
            onSchedule:()=>_open(_schoolSchedule())))),
        WorkspaceShortcut(icon:Icons.calendar_month_outlined,title:_t('Lịch học','Timetable'),
          onTap:()=>_open(_schoolSchedule())),
        WorkspaceShortcut(icon:Icons.event_note_outlined,title:examCalendarTitle,
          onTap:()=>_open(ExamCalendarPage(uid:widget.uid,schoolId:school,role:'school_admin',schoolName:name))),
      ],
      WorkspaceShortcut(icon:Icons.upload_file_rounded,title:_t('Nhập dữ liệu','Import data'),
        onTap:()=>_open(SchoolTimetableAdmin(uid:widget.uid,schoolId:school,schoolName:name))),
      if(RestApiConfig.configured)
        WorkspaceShortcut(icon:Icons.sync_rounded,title:_t('Đồng bộ','Sync'),
          onTap:()=>_open(SchoolApiSyncPage(uid:widget.uid,schoolId:school,schoolName:name))),
    ]);
  }
  List<Widget> _schoolPage(int page) {
    final school = widget.schoolId!, name = _scope;
    switch (page) {
      case 1: return [
        _card(Icons.fact_check_outlined, 'reviewSchools'.tr, _ReviewSchools(school: school)),
        if (RestApiConfig.configured) ...[
          _card(Icons.warning_amber_rounded, _t('Lịch cần kiểm tra','Schedule review'),
            TimetableReviewPage(uid: widget.uid, schoolId: school, role: 'school_admin')),
          _card(Icons.history_rounded, 'lessonChangeAudit'.tr,
            LessonChangeAuditPage(uid:widget.uid,schoolId:school,schoolName:name),
            description:_t('Báo nghỉ, học bù, thay đổi','Cancellations, makeups and changes')),
          WorkspaceActionCard(icon:Icons.bar_chart_rounded,title:'analyticsTitle'.tr,
            onTap:()=>setState(()=>_selected=3)),
          _card(Icons.campaign_outlined, announcementTitle,
            SchoolAnnouncementsPage(uid:widget.uid,schoolId:school,role:'school_admin',schoolName:name)),
        ],
      ];
      case 3: return [
        if (RestApiConfig.configured) ...[
          _card(Icons.history_rounded, 'lessonChangeAudit'.tr,
            LessonChangeAuditPage(uid: widget.uid, schoolId: school, schoolName: name)),
          _card(Icons.campaign_outlined, announcementTitle,
            SchoolAnnouncementsPage(uid: widget.uid, schoolId: school, role: 'school_admin', schoolName: name)),
          _card(Icons.support_agent_rounded, portalAssistantTitle,
            PortalAssistantPage(uid: widget.uid, schoolId: school, schoolName: name)),
        ],
      ];
      default: return [];
    }
  }

  List<String> get _labels => _platform
    ? [_t('Tổng quan','Overview'), _t('Trường học','Schools'), _t('Tài khoản','Accounts'),
      _t('Hệ thống','System'), _t('Cá nhân','Profile')]
    : [_t('Tổng quan','Overview'), _t('Quản lý','Manage'), _t('Điểm danh','Attendance'),
      _t('Báo cáo','Reports'), _t('Cá nhân','Profile')];
  List<IconData> get _icons => _platform
    ? [Icons.home_outlined, Icons.account_balance_outlined, Icons.groups_outlined,
      Icons.monitor_heart_outlined, Icons.person_outline_rounded]
    : [Icons.home_outlined, Icons.grid_view_rounded, Icons.fact_check_outlined,
      Icons.bar_chart_rounded, Icons.person_outline_rounded];

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final labels = _labels, icons = _icons;
    final actions = _platform ? _platformPage(_selected) : _schoolPage(_selected);
    final children = <Widget>[
      Row(children: [
        const AuthBrandMark(size: 42), const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(labels[_selected], style: TextStyle(color: p.ink, fontSize: 23, fontWeight: FontWeight.w800)),
          Text(_scope, style: TextStyle(color: p.muted)),
        ])),
      ]),
      const SizedBox(height: 20),
      if (_selected == 0) ...[
        WorkspaceScopeHeader(icon: _platform ? Icons.admin_panel_settings_outlined : Icons.school_outlined,
          title: _platform ? _t('Quản trị hệ thống','Platform administration') : _t('Đại diện trường','School representative'),
          scope: _scope),
        const SizedBox(height: 20),
        WorkspaceShortcutGroup(title: _t('Truy cập nhanh','Quick access'), shortcuts: [
          for (var i = 1; i <= 3; i++)
            WorkspaceShortcut(icon: icons[i], title: labels[i], onTap: () => setState(() => _selected = i)),
        ]),
        const SizedBox(height: 20),
        if(!_platform)...[_schoolDataTools(),const SizedBox(height:20)],
        WorkspaceActionSection(title: _platform?_t('Công việc quản lý','Management tasks'):_t('Kiểm soát','Oversight'),
          children: _platform ? _platformPage(1) : _schoolPage(1)),
      ] else if (_selected == 4) ...[
        if (RestApiConfig.configured)WorkspaceMenuGroup(title:_t('Tài khoản','Account'),children:[
          WorkspaceMenuRow(icon:Icons.person_outline,title:_t('Thông tin cá nhân','Personal profile'),
            onTap:()=>_open(UserProfilePage(uid:widget.uid,mode:UserProfileMode.profile))),
          WorkspaceMenuRow(icon:Icons.shield_outlined,title:_t('Bảo mật và khôi phục','Security and recovery'),
            onTap:()=>_open(UserProfilePage(uid:widget.uid,mode:UserProfileMode.security))),
          WorkspaceMenuRow(icon:Icons.manage_accounts_outlined,title:_t('Quản lý tài khoản','Manage account'),
            onTap:()=>_open(V2AccountManagePage(uid:widget.uid,
              onProfile:()=>_open(UserProfilePage(uid:widget.uid,mode:UserProfileMode.profile)),
              onSecurity:()=>_open(UserProfilePage(uid:widget.uid,mode:UserProfileMode.security)),
              onDeletion:()=>_open(AccountLifecyclePage(uid:widget.uid))))),
          WorkspaceMenuRow(icon:Icons.qr_code_2,title:_t('QR cá nhân','Personal QR'),
            onTap:()=>_open(V2IdentityCodePage(uid:widget.uid))),
        ]),
        const SizedBox(height:12),
        WorkspaceMenuGroup(title:_t('Cài đặt và trợ giúp','Settings and help'),children:[
          WorkspaceMenuRow(icon:Icons.notifications_none,title:_t('Thông báo và âm thanh','Notifications and sound'),
            onTap:()=>_open(V2ManagementNotificationSettings(uid:widget.uid,scope:widget.schoolId??'platform',bottomNavigationBar:_detailNav(selected:4)))),
          WorkspaceMenuRow(icon:Icons.smart_toy_outlined,title:_t('Thiết lập QIRI','QIRI settings'),onTap:_openQiri),
          WorkspaceMenuRow(icon:Icons.palette_outlined,title:_t('Giao diện và ngôn ngữ','Appearance and language'),
            onTap:()=>_open(const V2AppearancePage())),
          WorkspaceMenuRow(icon:Icons.help_outline,title:_t('Trợ giúp và hỗ trợ','Help and support'),
            onTap:()=>_open(const V2SupportPage())),
        ]),
        const SizedBox(height: 12),
        WorkspaceActionCard(icon: Icons.swap_horiz_rounded, title: _t('Đổi không gian làm việc','Switch workspace'),
          onTap: () => Navigator.of(context).pop()),
      ] else if(!_platform&&_selected==1)...[
        _schoolDataTools(),const SizedBox(height:20),
        V2Heading(title:_t('Kiểm soát','Oversight'),leading:const V2IconBox(icon:Icons.admin_panel_settings_outlined)),
        const SizedBox(height:8),
        ...actions,
      ] else if (actions.isEmpty)
        V2DataState(icon:Icons.cloud_off_outlined,title:'dashboardNotConnected'.tr)
      else
        WorkspaceActionSection(title: labels[_selected], children: actions),
    ];
    final wide = WorkspaceLayout.wideNavigation(MediaQuery.sizeOf(context).width,
      MediaQuery.textScalerOf(context).scale(1));
    Widget content = _platform&&_selected==0
      ? PlatformOverviewPage(uid:widget.uid,
          onSchools:()=>setState(()=>_selected=1),onAccounts:()=>setState(()=>_selected=2),
          onSystem:()=>setState(()=>_selected=3),onUtilities:_openUtilities,utilities:_utilityLinks(),
          onAudit:()=>_open(PlatformAuditPage(uid:widget.uid,
            onOperations:()=>_open(OperationsStatusPage(uid:widget.uid)))))
      : !_platform&&_selected==0
        ? V2SchoolOverview(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope,
            onSync:_sync,onAudit:_audit,onUtilities:_openUtilities,onNotifications:_openInbox,
            management:_managementLinks(),utilities:_utilityLinks())
      : _platform&&_selected==1
        ? PlatformSchoolDirectoryPage(uid:widget.uid,embedded:true,
            onRegistration:()=>_open(SchoolRegistrationReview(reviewer:widget.uid)),
            onMembershipReview:()=>_open(const _ReviewSchools()))
      : _platform&&_selected==2
        ? PlatformAccountsPage(uid:widget.uid,embedded:true)
      : _platform&&_selected==3
        ? OperationsStatusPage(uid:widget.uid,embedded:true,actions:[
            _card(Icons.history_rounded,_t('Nhật ký quản trị','Administration audit'),PlatformAuditPage(uid:widget.uid)),
            _card(Icons.bar_chart_rounded,'analyticsPlatform'.tr,PlatformAnalyticsPage(uid:widget.uid)),
            _card(Icons.support_agent_rounded,portalAssistantTitle,PortalAssistantPage(uid:widget.uid,platform:true)),
          ])
      : !_platform&&_selected==2
      ? SchoolAttendanceMonitorPage(key:ValueKey('school-day-${widget.schoolId}'),
          uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope,embedded:true,
          onReports:()=>setState(()=>_selected=3))
      : !_platform&&_selected==3
        ? AttendanceAnalyticsPage(key:ValueKey('school-report-${widget.schoolId}'),
            uid:widget.uid,schoolId:widget.schoolId!,role:'school_admin',schoolName:_scope,embedded:true,
            header:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(_t('Báo cáo chuyên cần','Attendance reports'),
                style:TextStyle(color:p.ink,fontSize:23,fontWeight:FontWeight.w800)),
              Text(_scope,style:TextStyle(color:p.muted)),
              const SizedBox(height:12),
              WorkspaceShortcutGroup(title:_t('Công cụ báo cáo','Reporting tools'),shortcuts:[
                WorkspaceShortcut(icon:Icons.history_rounded,title:'lessonChangeAudit'.tr,
                  onTap:()=>_open(LessonChangeAuditPage(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope))),
                WorkspaceShortcut(icon:Icons.campaign_outlined,title:announcementTitle,
                  onTap:()=>_open(SchoolAnnouncementsPage(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope,role:'school_admin'))),
                WorkspaceShortcut(icon:Icons.support_agent_rounded,title:portalAssistantTitle,
                  onTap:()=>_open(PortalAssistantPage(uid:widget.uid,schoolId:widget.schoolId!,schoolName:_scope))),
              ]),
            ]))
        : WorkspaceDetailList(children: children);
    if(_selected==0){
      if(_qiriEnabled&&RestApiConfig.configured)content=QiriBubble(key:ValueKey(_qiriReset),initialPosition:_qiriReset>0?const Offset(1,.08):null,child:content,open:_openQiri,hide:()=>_setQiri(false));
      content=SafeArea(bottom:false,child:Column(children:[
        V2HomeHeader(role:_roleTitle,onUtilities:_openUtilities,onNotifications:_openInbox),
        Expanded(child:content),
      ]));
    }
    return Scaffold(backgroundColor:p.background,
      appBar:_selected==0?null:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,
        leading:BackButton(onPressed:()=>_tab(0)),
        title:Text(_platform&&_selected==1?_t('Quản lý trường','Manage schools'):
          _platform&&_selected==2?_t('Tài khoản hệ thống','System accounts'):labels[_selected])),
      body: wide ? Row(children: [
        NavigationRail(backgroundColor: p.panel, indicatorColor: p.accentSoft,
          selectedIndex: _selected, labelType: NavigationRailLabelType.all,
          onDestinationSelected: (value) => setState(() => _selected = value),
          destinations: [
            for (var i = 0; i < labels.length; i++)
              NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i])),
          ]),
        VerticalDivider(color: p.border, width: 1), Expanded(child: content),
      ]) : content,
      bottomNavigationBar: wide ? null : Material(color: p.panel,
        child: SafeArea(top: false, child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(child: Semantics(selected: _selected == i, button: true,
              child: InkWell(key: ValueKey('management-v2-nav-$i'),
                onTap: () => setState(() => _selected = i),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 46, height: 34,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(13),
                        color: _selected == i ? p.accentSoft : Colors.transparent),
                      child: Icon(icons[i], size: 23, color: _selected == i ? p.accent : p.muted)),
                    const SizedBox(height: 4),
                    Text(labels[i], textAlign: TextAlign.center, maxLines: 2,
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11,
                        color: _selected == i ? p.accent : p.muted, fontWeight: FontWeight.w600)),
                  ]))))),
        ]))),
    );
  }
}

class _ReviewSchools extends StatefulWidget {
  final String? school;
  const _ReviewSchools({this.school});
  @override
  State<_ReviewSchools> createState() => _ReviewSchoolsState();
}

class _ReviewSchoolsState extends State<_ReviewSchools> {
  bool busy = false;
  late Future<List<RequestDoc>> rows = loadRows();

  Future<List<RequestDoc>> loadRows() async {
    Query<Map<String, dynamic>> query =
        FirebaseFirestore.instance.collectionGroup('membership_requests');
    if (widget.school != null) {
      query = query.where('schoolId', isEqualTo: widget.school);
    }
    final snapshot = await query.get(const GetOptions(source: Source.server));
    return snapshot.docs.where((doc) {
      final parts = doc.reference.path.split('/');
      return parts.length == 4 && parts.first == 'users' &&
          doc.data()['status'] == 'pending' &&
          ['lecturer','student'].contains(doc.data()['requestedRole']);
    }).toList();
  }

  String description(RequestDoc doc) {
    final data = doc.data();
    final role = data['requestedRole'] as String;
    return '${data['schoolId']} · ${role.tr}\nUID: ${doc.reference.parent.parent!.id}';
  }

  Future<void> decide(RequestDoc doc, bool approve) async {
    if (busy) return;
    final reviewer = FirebaseAuth.instance.currentUser?.uid;
    final owner = doc.reference.parent.parent!;
    if (reviewer == null || reviewer == owner.id) return;
    // Lock before the dialog, not after, to prevent duplicate confirmations.
    setState(() => busy = true);
    try {
      final action = (approve ? 'reviewApprove' : 'reviewReject').tr;
      final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text(action),
        content: SelectableText(description(doc)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ));
      if (!mounted || yes != true) return;
      final result = await resolveReviewDecision(
        approve: approve,
        commit: () async {
          if (FirebaseAuth.instance.currentUser?.uid != reviewer) throw StateError('Account changed.');
          final batch = FirebaseFirestore.instance.batch();
          batch.update(doc.reference, {
            'status': approve ? 'approved' : 'rejected',
            'reviewedBy': reviewer, 'reviewedAt': FieldValue.serverTimestamp(),
          });
          if (approve) {
            batch.set(owner.collection('memberships').doc(doc.id), {
              'schoolId': doc.data()['schoolId'], 'role': doc.data()['requestedRole'],
              'status': 'active', 'approvedBy': reviewer,
              'approvedAt': FieldValue.serverTimestamp(),
            });
          }
          await batch.commit();
        },
        readServerStatus: () async {
          if (FirebaseAuth.instance.currentUser?.uid != reviewer) throw StateError('Account changed.');
          final fresh = await doc.reference.get(const GetOptions(source: Source.server));
          if (FirebaseAuth.instance.currentUser?.uid != reviewer) throw StateError('Account changed.');
          return fresh.data()?['status'] as String?;
        },
      );
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != reviewer) return;
      setState(() => rows = loadRows());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.messageKey.tr)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return PopScope(canPop: !busy, child: AuthShell(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('reviewSchools'.tr, style: TextStyle(color: p.ink,
          fontWeight: FontWeight.w800, fontSize: 24)),
        const SizedBox(height: 12),
        if (widget.school != null) ...[
          Text(widget.school!, style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
        ],
        Text('reviewUidHint'.tr, style: TextStyle(color: p.muted)),
        const SizedBox(height: 16),
        FutureBuilder<List<RequestDoc>>(
          future: rows,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done || busy) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) return Text('reviewListUnavailable'.tr, style: TextStyle(color: p.muted));
            final docs = snapshot.data ?? <RequestDoc>[];
            if (docs.isEmpty) return Text('reviewNone'.tr);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final doc in docs) ...[
                Divider(color: p.border),
                SelectableText(description(doc), style: TextStyle(color: p.ink)),
                if (doc.reference.parent.parent!.id == FirebaseAuth.instance.currentUser?.uid)
                  Text('reviewSelf'.tr, style: TextStyle(color: p.muted))
                else Wrap(spacing: 10, children: [
                  FilledButton(onPressed: () => decide(doc, true),
                    style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
                    child: Text('reviewApprove'.tr)),
                  TextButton(onPressed: () => decide(doc, false),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: Text('reviewReject'.tr)),
                ]),
              ],
            ]);
          },
        ),
        TextButton.icon(onPressed: busy ? null : () => setState(() => rows = loadRows()),
          style: TextButton.styleFrom(foregroundColor: p.accent),
          icon: const Icon(Icons.refresh), label: Text('workspaceRefresh'.tr)),
      ],
    )));
  }
}
