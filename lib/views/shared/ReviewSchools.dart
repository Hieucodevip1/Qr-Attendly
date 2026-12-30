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
import 'package:get/get.dart';
import 'package:qr_attendly/services/ReviewDecisionResult.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/SchoolRegistrationPage.dart';
import 'package:qr_attendly/views/shared/SchoolTimetableAdmin.dart';
import 'package:qr_attendly/views/shared/SchoolApiSyncPage.dart';
import 'package:qr_attendly/views/shared/AccountManagementPages.dart';
import 'package:qr_attendly/views/shared/OperationsStatusPage.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/config/rest_api.dart';

typedef RequestDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

class _ReviewAccess {
  final bool platform;
  final List<String> schools;
  const _ReviewAccess(this.platform, this.schools);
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

  Future<_ReviewAccess> _load() async {
    final db = FirebaseFirestore.instance;
    final uid = widget.uid;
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
