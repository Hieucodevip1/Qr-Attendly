import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/PersonalExamPage.dart';
import 'package:qr_attendly/views/shared/ExamCalendarPage.dart';
import 'package:qr_attendly/views/shared/QiriBubble.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/V2AccountSettingsPages.dart';
import 'package:qr_attendly/views/shared/V2SchoolLinksPage.dart';
import 'package:qr_attendly/views/shared/AccountManagementPages.dart';
import 'package:qr_attendly/services/WorkspaceRefresh.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/SchoolAnnouncementsPage.dart';
import 'package:qr_attendly/views/shared/UserProfilePage.dart';
import 'package:qr_attendly/views/shared/AcademicAssistantPage.dart';
import 'package:qr_attendly/services/AcademicAssistantService.dart';
import 'package:qr_attendly/views/shared/TimetableReviewPage.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';
import 'package:qr_attendly/views/shared/InitialPasswordNoticeSheet.dart';
import 'package:qr_attendly/views/shared/InitialDemoPasswordPage.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/views/shared/SmartTimetableImportPage.dart';
import 'package:qr_attendly/views/shared/TeachingSchedulePage.dart';
import 'package:qr_attendly/views/shared/IndependentClassesPage.dart';
import 'dart:async';
import 'package:qr_attendly/services/WorkspaceSound.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/ThemeController.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/views/shared/SchoolSchedulePanel.dart';
import 'package:qr_attendly/views/shared/AttendancePages.dart';
import 'package:qr_attendly/views/shared/AttendanceRecordsPage.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';
import 'package:qr_attendly/views/shared/LeaveRequestsPage.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/SchoolInboxPage.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/services/WorkspacePush.dart';

/// Separate Account V2 navigation. Academic pages remain read-only connection
/// states until their school-scoped APIs are available.
class SchoolDashboard extends StatefulWidget {
  final SchoolMembership membership;
  final String schoolName;
  final String accountUid;
  final String displayName;
  final String email;
  final VoidCallback onSwitchSchool;
  final ValueChanged<SchoolMembership>? onSelectMembership;
  final ValueChanged<String>? onDisplayNameChanged;
  final VoidCallback? onSignOut;

  /// Shows the "Bảo vệ tài khoản" notice over the home for demo accounts that
  /// signed in with the initial password.
  final bool initialPasswordNotice;
  final int initialPasswordMinLength;

  const SchoolDashboard({
    super.key,
    required this.membership,
    required this.schoolName,
    this.accountUid = '',
    this.displayName = '',
    this.email = '',
    required this.onSwitchSchool,this.onSelectMembership,this.onDisplayNameChanged,
    this.onSignOut,
    this.initialPasswordNotice = false,
    this.initialPasswordMinLength = ordinaryPasswordMinimum,
  });

  @override
  State<SchoolDashboard> createState() => _SchoolDashboardState();
}

class _SchoolDashboardState extends State<SchoolDashboard> with WidgetsBindingObserver {
  int _selected = 0;
  String? _editedDisplayName;
  bool _weekHistory=false,_todayLessons=false,_examView=false;
  bool _qiriEnabled=QiriPreferences.enabled();
  int _qiriReset=0;
  late AcademicConversation _conversation=AcademicConversation(widget.accountUid,widget.membership.schoolId,widget.membership.role);
  final _refresh=WorkspaceRefresh();
  bool get _qiriAvailable=>_hasInbox&&['student','lecturer'].contains(widget.membership.role);
  String get _visibleEmail=>widget.email.toLowerCase().endsWith('@example.test')?'':widget.email.trim();
  void _setQiri(bool value){
    setState(()=>_qiriEnabled=value);
    unawaited(QiriPreferences.saveEnabled(value));
  }
  void _resetQiri(){QiriPreferences.savePosition(const Offset(1,.08));setState(()=>_qiriReset++);}
  void _openQiri(){
    if(!_qiriAvailable)return;
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AcademicAssistantPage(
      schoolName:widget.schoolName,conversation:_conversation,qiriEnabled:_qiriEnabled,onQiriChanged:_setQiri,onResetPosition:_resetQiri,settingsNavigationBar:_detailNav(selected:4),service:AcademicAssistantService(
        uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,
      ),
    )));
  }
  SchoolInbox? _inbox;
  bool _inboxLoading=false,_pushFlowBusy=false,_requestedPush=false;
  Timer? _inboxTimer;
  StreamSubscription<RemoteMessage>? _pushMessages,_pushTaps;
  bool get _hasInbox=>RestApiConfig.configured&&widget.accountUid.isNotEmpty;

  @override
  void initState(){
    super.initState();
    _refresh.add(_refreshInbox);
    if (widget.initialPasswordNotice && widget.accountUid.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_showInitialPasswordNotice()));
    }
    if(!_hasInbox)return;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshInbox());
    _inboxTimer=Timer.periodic(Duration(seconds:RestApiConfig.localDemo?20:60),(_){
      if(mounted&&ModalRoute.of(context)?.isCurrent==true)_refreshInbox();
    });
    if(WorkspacePush.supported){
      WidgetsBinding.instance.addPostFrameCallback((_)=>unawaited(_offerPushPermission()));
      _pushMessages=FirebaseMessaging.onMessage.listen((message){
        if(message.data['type']=='qr_inbox')_refreshInbox();
      });
      // A push opens the app, not an unverified school or a camera.
      _pushTaps=FirebaseMessaging.onMessageOpenedApp.listen((message){
        if(message.data['type']=='qr_inbox')_refreshInbox();
      });
    }
  }
  Future<void> _showInitialPasswordNotice() async {
    if (!mounted) return;
    final action = await InitialPasswordNoticeSheet.show(context);
    if (!mounted || action == null) return;
    if (action == InitialPasswordNoticeAction.never) {
      try {
        await GetStorage().write(passwordReminderKey(widget.accountUid), false);
      } catch (_) {
        // Local preference only; the notice stays optional.
      }
    }
    if (action == InitialPasswordNoticeAction.change && mounted) {
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
        InitialDemoPasswordPage(uid: widget.accountUid,
          minimumLength: widget.initialPasswordMinLength,canDefer:true,bottomNavigationBar:_detailNav(selected:4))));
    }
  }

  @override
  void didUpdateWidget(covariant SchoolDashboard oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.accountUid!=widget.accountUid||oldWidget.membership.schoolId!=widget.membership.schoolId||
       oldWidget.membership.role!=widget.membership.role){
      _conversation.clear();
      _conversation=AcademicConversation(widget.accountUid,widget.membership.schoolId,widget.membership.role);
      _inbox=null;_weekHistory=false;_todayLessons=false;_examView=false;
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&_hasInbox){
      _refreshInbox();
      if(WorkspacePush.supported&&!_pushFlowBusy&&(_requestedPush||WorkspacePush.consented(widget.accountUid)))
        unawaited(_resumePushPermission());
    }
  }
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    _conversation.clear();_refresh.remove(_refreshInbox);
    _inboxTimer?.cancel();_pushMessages?.cancel();_pushTaps?.cancel();
    super.dispose();
  }
  Future<void> _initializeReminderDefaults()async{
    await SchoolInboxService(uid:widget.accountUid,schoolId:widget.membership.schoolId,
      role:widget.membership.role).enableReminderDefaults();
    if(mounted)await _refreshInbox();
  }
  void _pushFeedback({required bool denied}){
    if(!mounted)return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content:Text((denied?'permissionNoticeDenied':'inboxPushError').tr),
      action:denied?SnackBarAction(label:'permissionOpenSettings'.tr,
        onPressed:(){unawaited(openAppSettings().then<void>((_){}).catchError((Object _){}));}):null,
      duration:const Duration(seconds:6)));
  }
  Future<void> _offerPushPermission()async{
    if(!mounted||_pushFlowBusy||!WorkspacePush.supported||WorkspacePush.explicitlyDisabled(widget.accountUid))return;
    if(ModalRoute.of(context)?.isCurrent!=true)return;
    _pushFlowBusy=true;
    try{
      final uid=widget.accountUid;
      final granted=await WorkspacePush.permissionGranted();
      if(!mounted||ModalRoute.of(context)?.isCurrent!=true)return;
      if(granted&&WorkspacePush.consented(uid)){
        await WorkspacePush.restore(uid);
        if(WorkspacePush.consented(uid))await _initializeReminderDefaults();
        return;
      }
      final p=AuthPalette.of(context);
      final allow=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        backgroundColor:p.panel,
        icon:Icon(Icons.notifications_active_outlined,color:p.accent,size:36),
        title:Text('permissionNoticeTitle'.tr,style:TextStyle(color:p.ink)),
        content:Text('permissionNoticeBody'.tr,style:TextStyle(color:p.ink)),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('permissionLater'.tr)),
          FilledButton(style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
            onPressed:()=>Navigator.pop(ctx,true),child:Text('permissionAllow'.tr)),
        ]));
      if(!mounted||allow!=true||ModalRoute.of(context)?.isCurrent!=true)return;
      _requestedPush=true;
      final registered=await WorkspacePush.enable(uid);
      if(WorkspacePush.consented(uid))await _initializeReminderDefaults();
      if(!registered&&mounted){
        final allowed=await WorkspacePush.permissionGranted();
        if(mounted)_pushFeedback(denied:!allowed);
      }
    }catch(_){if(mounted)_pushFeedback(denied:false);}
    finally{_pushFlowBusy=false;}
  }
  // If the user granted permission from system Settings, resume silently.
  // Never raise another permission prompt during the same workspace visit.
  Future<void> _resumePushPermission()async{
    if(_pushFlowBusy||!mounted||WorkspacePush.explicitlyDisabled(widget.accountUid))return;
    _pushFlowBusy=true;
    try{
      final wasActive=WorkspacePush.optedIn(widget.accountUid);
      final granted=await WorkspacePush.permissionGranted();
      if(!mounted||!granted)return;
      if(wasActive&&WorkspacePush.optedIn(widget.accountUid))return;
      if(WorkspacePush.consented(widget.accountUid)){
        await WorkspacePush.restore(widget.accountUid);
      }else if(_requestedPush){
        await WorkspacePush.enable(widget.accountUid);
      }
      if(WorkspacePush.consented(widget.accountUid))await _initializeReminderDefaults();
    }catch(_){/* Notification permissions must not block other features. */}
    finally{_pushFlowBusy=false;}
  }
  Future<void> _refreshInbox()async{
    if(!_hasInbox||_inboxLoading||!mounted)return;
    final uid=widget.accountUid,school=widget.membership.schoolId,role=widget.membership.role;
    bool active()=>mounted&&uid==widget.accountUid&&school==widget.membership.schoolId&&role==widget.membership.role;
    _inboxLoading=true;
    try{
      final data=await SchoolInboxService(uid:uid,schoolId:school,role:role).list();
      if(active()){
        setState(()=>_inbox=data);
        WorkspaceSound.observe(widget.accountUid,widget.membership.schoolId,widget.membership.role,data);
      }
    }catch(e){if(active()&&workspaceAccessDenied(e))setState((){_inbox=null;_conversation.clear();});}
    finally{_inboxLoading=false;}
  }
  Widget _detailNav({int selected=-1}){
    final route=ModalRoute.of(context);
    return V2RoleNavigationBar(selected:selected,primary:_lecturer?null:2,
      labels:['home'.tr,_lecturer?profileText('Lịch dạy','Teaching'):'dashboardNavSchedule'.tr,
        _lecturer?profileText('Lớp học','Classes'):'dashboardNavQr'.tr,profileText('Thống kê','Statistics'),profileText('Cá nhân','Profile')],
      icons:[Icons.home_outlined,Icons.calendar_month_outlined,_lecturer?Icons.groups_outlined:Icons.qr_code_scanner_rounded,
        Icons.bar_chart_rounded,Icons.person_outline_rounded],
      onSelected:(v){if(route!=null&&mounted){Navigator.of(context).popUntil((r)=>identical(r,route));_selectPage(v);}});
  }
  Future<void> _openInbox()async{
    if(!_hasInbox){
      _openDetail('dashboardNotifications'.tr,Icons.notifications_none_rounded,'dashboardNotificationsUnavailable'.tr);
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolInboxPage(
      uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,schoolName:widget.schoolName,view:InboxView.inbox,bottomNavigationBar:_detailNav(),settingsNavigationBar:_detailNav(selected:4))));
    if(mounted)await _refreshInbox();
  }

  Future<void> _openNotificationSettings()async{
    if(!_hasInbox)return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolInboxPage(
      uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,
      schoolName:widget.schoolName,view:InboxView.settings,bottomNavigationBar:_detailNav(selected:4))));
    if(mounted)await _refreshInbox();
  }
  void _openProfile(UserProfileMode mode)=>Navigator.of(context).push<void>(MaterialPageRoute(
    builder:(_)=>UserProfilePage(uid:widget.accountUid,mode:mode,schoolId:widget.membership.schoolId,role:widget.membership.role,
      bottomNavigationBar:_detailNav(selected:4),onDisplayNameChanged:(name){if(mounted){setState(()=>_editedDisplayName=name);widget.onDisplayNameChanged?.call(name);}})));
  Widget _reportTabs({required bool classes}){
    final alternate=classes?_todayLessons:_weekHistory;
    void select(bool value)=>setState((){if(classes){_todayLessons=value;}else{_weekHistory=value;}});
    return Padding(padding:const EdgeInsets.only(bottom:12),child:V2Tabs(tabs:[
      V2Tab(label:profileText('Học kỳ','Semester'),selected:!alternate,onTap:()=>select(false)),
      if(!classes||!_archived)V2Tab(
        label:classes?profileText('Buổi hôm nay','Today’s lessons'):profileText('Theo tuần','Weekly history'),
        selected:alternate,onTap:()=>select(true)),
    ]));
  }

  SchoolNotification? get _activeScan{
    if(_lecturer)return null;
    for(final item in _inbox?.items??const <SchoolNotification>[]){
      if(item.scanAvailable(DateTime.now()))return item;
    }
    return null;
  }

  bool get _lecturer => widget.membership.lecturer;
  bool get _archived=>widget.membership.academicTerm?.archived==true;
  String get _scopeStatus=>_archived?'independentArchived'.tr:widget.membership.independent?'independentDisclaimer'.tr:'dashboardActive'.tr;
  String get _name => _editedDisplayName?.isNotEmpty==true?_editedDisplayName!:widget.displayName.trim().isNotEmpty
      ? widget.displayName.trim()
      : _visibleEmail.isNotEmpty ? _visibleEmail : 'QR Attendly';
  String get _qrTitle => (_lecturer ? 'dashboardOpenAttendance' : 'dashboardScan').tr;
  String get _scheduleTitle => (_lecturer ? 'dashboardTeachingSchedule' : 'dashboardSchedule').tr;

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final labels = [
      'home'.tr,
      _lecturer ? profileText('Lịch dạy','Teaching') : 'dashboardNavSchedule'.tr,
      _lecturer ? profileText('Lớp học','Classes') : 'dashboardNavQr'.tr,
      profileText('Thống kê','Statistics'),
      profileText('Cá nhân','Profile'),
    ];
    final icons = [
      Icons.home_outlined,
      Icons.calendar_month_outlined,
      _lecturer ? Icons.groups_outlined : Icons.qr_code_scanner_rounded,
      Icons.bar_chart_rounded,
      Icons.person_outline_rounded,
    ];
    final selectedIcons = [
      Icons.home_rounded,
      Icons.calendar_month_rounded,
      icons[2],
      Icons.bar_chart_rounded,
      Icons.person_rounded,
    ];
    const keys = ['home', 'schedule', 'qr', 'attendance', 'account'];

    final size=MediaQuery.sizeOf(context);
    final wide=WorkspaceLayout.wideNavigation(size.width,MediaQuery.textScalerOf(context).scale(1));
    final compact=WorkspaceLayout.compactOf(context);
    final inset=wide?32.0:WorkspaceLayout.pageInset(size.width);
    final showReport=_hasInbox&&((_selected==3&&!_weekHistory)||(_selected==2&&_lecturer&&!_todayLessons));
    Widget content=showReport?KeyedSubtree(key:ValueKey('dashboard-page-${keys[_selected]}'),
      child:AttendanceAnalyticsPage(
        key:ValueKey('report:${widget.accountUid}:${widget.membership.schoolId}:${widget.membership.role}:$_selected'),
        embedded:true,classDirectory:_selected==2,uid:widget.accountUid,schoolId:widget.membership.schoolId,
        role:widget.membership.role,schoolName:widget.schoolName,refresh:_refresh,academicTerm:widget.membership.academicTerm,
        onOpenSchedule:_selected==2&&!_archived?()=>setState(()=>_selected=1):null,
        header:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(_lecturer)...[..._heading(p,_selected==2?profileText('Lớp học','Classes'):profileText('Thống kê chuyên cần','Attendance statistics')),
          _reportTabs(classes:_selected==2)] else Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>setState(()=>_weekHistory=true),child:Text(profileText('Theo tuần','Weekly history')))),
          if(_selected==2&&!_archived)TextButton.icon(
            key:const Key('classes-all-schools-schedule'),icon:const Icon(Icons.calendar_month_outlined),
            label:Text('teachingScheduleTitle'.tr),
            onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TeachingSchedulePage(uid:widget.accountUid)))),
        ]),
      )):Center(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:1000),
      child:RefreshIndicator(onRefresh:_refresh.run,child:ListView(key:ValueKey('dashboard-page-${keys[_selected]}'),
        physics:const AlwaysScrollableScrollPhysics(),
        padding:EdgeInsets.fromLTRB(inset,wide?24:compact?10:14,inset,24),children:[
          if(wide&&_hasInbox&&const [0,1,3].contains(_selected))
            Align(alignment:Alignment.centerRight,child:IconButton(tooltip:'workspaceRefresh'.tr,
              onPressed:()=>_refresh.run(),icon:const Icon(Icons.refresh))),
          ..._page(p),
        ])),
    ));
    if(_selected==1&&_examView&&_hasInbox){
      final header=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        ..._heading(p,_scheduleTitle),_calendarTabs(),const SizedBox(height:12),
      ]);
      content=KeyedSubtree(key:const ValueKey('dashboard-page-schedule'),
        child:widget.membership.independent?
          PersonalExamPage(key:ValueKey('exams:${widget.accountUid}:${widget.membership.schoolId}'),uid:widget.accountUid,header:header):
          ExamCalendarPage(key:ValueKey('exams:${widget.accountUid}:${widget.membership.schoolId}'),uid:widget.accountUid,
            schoolId:widget.membership.schoolId,role:widget.membership.role,schoolName:widget.schoolName,header:header));
    }
    if(_selected==0&&_qiriAvailable&&_qiriEnabled)content=QiriBubble(key:ValueKey(_qiriReset),child:content,open:_openQiri,hide:()=>_setQiri(false));
    if(_selected==3&&!_lecturer&&showReport)content=Column(children:[
      Material(color:p.panel,child:Row(children:[BackButton(onPressed:()=>_selectPage(0)),Expanded(child:Text(profileText('Thống kê chuyên cần','Attendance statistics'),style:TextStyle(color:p.ink,fontSize:19,fontWeight:FontWeight.w800)))])),
      Expanded(child:content),
    ]);
    if(_selected==4)content=Column(children:[
      Material(color:p.panel,child:Row(children:[BackButton(onPressed:()=>_selectPage(0)),Text(profileText('Cá nhân','Profile'),style:TextStyle(color:p.ink,fontSize:20,fontWeight:FontWeight.w800))])),
      Expanded(child:content),
    ]);
    if(_selected==0)content=Column(children:[
      V2HomeHeader(role:widget.membership.role.tr,onUtilities:_openUtilities,
        onNotifications:_openInbox,unread:(_inbox?.unread??0)>0),
      Expanded(child:content),
    ]);
    return Scaffold(
      backgroundColor:p.background,
      body:SafeArea(bottom:wide,child:wide?Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Material(color:p.panel,child:SizedBox(width:248,child:SingleChildScrollView(
          padding:const EdgeInsets.fromLTRB(16,24,16,20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[const AuthBrandMark(size:40),const SizedBox(width:10),
              Expanded(child:Text('QR Attendly',style:TextStyle(color:p.ink,fontSize:19,fontWeight:FontWeight.w800)))]),
            const SizedBox(height:24),
            Text(widget.schoolName,style:TextStyle(color:p.ink,fontWeight:FontWeight.w700),maxLines:3,overflow:TextOverflow.ellipsis),
            Text(widget.membership.role.tr,style:TextStyle(color:p.muted)),
            TextButton.icon(onPressed:widget.onSwitchSchool,icon:const Icon(Icons.swap_horiz_rounded),
              label:Text(profileText('Đổi trường / lớp','Switch school / class'))),
            const Divider(height:24),
            for(var i=0;i<labels.length;i++)Padding(padding:const EdgeInsets.only(bottom:6),child:_navItem(p,i,keys[i],labels[i],
              _selected==i?selectedIcons[i]:icons[i],wide:true)),
            const Divider(height:24),
            ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:8),leading:Icon(Icons.notifications_none_rounded,color:p.accent),
              title:Text('dashboardNotifications'.tr),onTap:_openInbox,trailing:(_inbox?.unread??0)>0?Badge(label:Text('${_inbox!.unread}')):null),
          ]),
        ))),
        VerticalDivider(width:1,thickness:1,color:p.border),
        Expanded(child:content),
      ]):content),
      bottomNavigationBar: wide ? null : Material(
        color: p.panel,
        child: SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Divider(height: 1, thickness: 1, color: p.border),
          Padding(padding: const EdgeInsets.fromLTRB(5,8,5,8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(child: _navItem(p, i, keys[i], labels[i],
                  _selected == i ? selectedIcons[i] : icons[i])),
            ])),
        ])),
      ),
    );
  }

  Widget _navItem(AuthPalette p, int index, String key, String label, IconData icon,{bool wide=false}) {
    final selected = _selected == index;
    final isQr = index == 2 && !_lecturer;
    final color = selected ? p.accent : p.muted;
    final compact = WorkspaceLayout.compactOf(context);
    final iconSlotHeight = compact ? 36.0 : 39.0;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius:BorderRadius.circular(14),
        key: ValueKey('nav-$key'),
        onTap: () => _selectPage(index),
        child: wide?Container(
          padding:const EdgeInsets.symmetric(horizontal:12,vertical:13),
          decoration:BoxDecoration(color:selected?p.accentSoft:Colors.transparent,borderRadius:BorderRadius.circular(14)),
          child:Row(children:[Icon(icon,color:isQr?p.accent:color,size:24),const SizedBox(width:12),
            Expanded(child:ExcludeSemantics(child:Text(label,style:TextStyle(color:color,fontSize:14,fontWeight:selected?FontWeight.w700:FontWeight.w500))))]),
        ):ConstrainedBox(constraints:const BoxConstraints(minHeight:54),child:Padding(
          padding: const EdgeInsets.fromLTRB(1, 0, 1, 0),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: iconSlotHeight, child: Center(child: Container(
              width: isQr ? 43 : 46,
              height: isQr ? iconSlotHeight : 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isQr ? p.button : selected ? p.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, size: isQr ? 23 : 22, color: isQr ? Colors.white : color),
            ))),
            const SizedBox(height: 2),
            ExcludeSemantics(child: Text(label,
              textAlign: TextAlign.center, softWrap:true,
              style: TextStyle(fontSize: 11, height: 1.2, color: color,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
          ]),
        )),
      ),
    );
  }

  void _selectPage(int index) {
    // Both bottom navigation and the primary home action follow the same
    // membership/archive and API availability checks.
    if (index == 2 && !_lecturer && !_archived &&
        RestApiConfig.configured && widget.accountUid.isNotEmpty) {
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
        AttendanceStudentPage(uid: widget.accountUid, schoolId: widget.membership.schoolId,onHome:()=>_selectPage(0))));
    } else {
      setState(() => _selected = index);
    }
  }

  List<Widget> _page(AuthPalette p) {
    switch (_selected) {
      case 1:
        return [
          ..._heading(p, _scheduleTitle),
          if(_hasInbox)...[_calendarTabs(),const SizedBox(height:12)],
          if (RestApiConfig.configured)
            SchoolSchedulePanel(refresh:_refresh,uid: widget.accountUid, schoolId: widget.membership.schoolId,
              role: widget.membership.role, schoolName: widget.schoolName)
          else _connectionCard(p, Icons.calendar_month_outlined, 'dashboardScheduleUnavailable'.tr),
        ];
      case 2:
        return [
          ..._heading(p, _lecturer ? profileText('Lớp học','Classes') : _qrTitle),
          if(_hasInbox&&_lecturer)_reportTabs(classes:true),
          if(_archived)Text('independentArchived'.tr)
          else if (RestApiConfig.configured && widget.accountUid.isNotEmpty) ...[
            if (_lecturer) ...[
              _actionTile(p, Icons.calendar_month_outlined, 'teachingScheduleTitle'.tr,
                () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => TeachingSchedulePage(uid: widget.accountUid)))),
              const SizedBox(height: 12),
              Text('attTodayLessons'.tr, style: _sectionTitle(p)),
              const SizedBox(height: 10),
              SchoolSchedulePanel(refresh:_refresh,uid: widget.accountUid, schoolId: widget.membership.schoolId,
                role: widget.membership.role, schoolName: widget.schoolName, todayOnly: true),
              const SizedBox(height: 12),
              _actionTile(p, Icons.calendar_month_outlined, 'attChooseLesson'.tr, () => setState(() => _selected = 1)),
              const SizedBox(height: 12),
              _actionTile(p, Icons.event_busy_outlined, 'attLeaveRequests'.tr, _openLeave),
              const SizedBox(height: 12),
              _actionTile(p, Icons.history, 'attHistory'.tr, () => setState(() => _selected = 3)),
            ] else _actionTile(p, Icons.qr_code_scanner_rounded, 'attStartCamera'.tr,
              () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
                AttendanceStudentPage(uid: widget.accountUid, schoolId: widget.membership.schoolId,onHome:()=>_selectPage(0))))),
          ] else _connectionCard(p, _lecturer ? Icons.qr_code_rounded : Icons.qr_code_scanner_rounded,
            (_lecturer ? 'dashboardOpenUnavailable' : 'dashboardScanUnavailable').tr),
        ];
      case 3:
        return [
          ..._heading(p, profileText('Thống kê chuyên cần','Attendance statistics')),
          if (RestApiConfig.configured && widget.accountUid.isNotEmpty) ...[
            _reportTabs(classes:false),
            AttendanceRecordsPanel(refresh:_refresh,uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,independentTerm:widget.membership.academicTerm),
          ] else ...[
            _summaryCard(p),
            const SizedBox(height:16),
            _connectionCard(p, Icons.fact_check_outlined, 'dashboardRecordsUnavailable'.tr),
          ],
        ];
      case 4:
        return _account(p);
      default:
        return _home(p);
    }
  }

  Widget _calendarTabs()=>V2Tabs(tabs:[
    V2Tab(key:const Key('schedule-lessons'),label:_lecturer?profileText('Lịch dạy','Teaching'):profileText('Lịch học','Timetable'),
      selected:!_examView,onTap:()=>setState(()=>_examView=false)),
    V2Tab(key:Key(widget.membership.independent?'schedule-personal-exams':'schedule-exams'),
      label:profileText('Lịch thi','Exams'),selected:_examView,onTap:()=>setState(()=>_examView=true)),
  ]);

  List<Widget> _heading(AuthPalette p, String title) => [
    V2Heading(title:title,subtitle:widget.schoolName,
      leading:IconButton(tooltip:MaterialLocalizations.of(context).backButtonTooltip,
        onPressed:()=>_selectPage(0),icon:Icon(Icons.arrow_back_rounded,color:p.ink)),),
    if(widget.membership.independent)Text(_scopeStatus,style:TextStyle(fontSize:12,color:p.muted)),
    const SizedBox(height:14),
  ];

  TextStyle _sectionTitle(AuthPalette p) => TextStyle(
    color: p.ink, fontSize: 17, fontWeight: FontWeight.w700,
  );

  List<Widget> _home(AuthPalette p) {
    final activeScan=_activeScan;
    final compact=WorkspaceLayout.compactOf(context);
    return [
    Align(alignment:Alignment.centerLeft,child:Material(color:p.panel,shape:RoundedRectangleBorder(
      borderRadius:BorderRadius.circular(8),side:BorderSide(color:p.border)),
      child:InkWell(key:const Key('switch-school'),onTap:widget.onSwitchSchool,
        borderRadius:BorderRadius.circular(8),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),child:Row(
          mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.business_outlined,color:p.muted,size:15),const SizedBox(width:6),
            Flexible(child:Text(widget.schoolName,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:p.muted,fontSize:11))),
            const SizedBox(width:5),Icon(Icons.expand_more_rounded,color:p.muted,size:17),
          ]))))),
    const SizedBox(height:10),
    V2HomeGreeting(name:_name,date:DateTime.now(),onProfile:()=>_selectPage(4),
      subtitle:widget.membership.independent?_scopeStatus:RestApiConfig.localDemo?profileText('Lịch demo','Demo schedule'):null),
    SizedBox(height: compact?10:14),
    if(activeScan!=null&&!_archived)...[
      _panel(p,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('inboxType_attendance_open'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)),
        const SizedBox(height:6),
        Text(activeScan.lessonTitle,style:TextStyle(color:p.muted)),
        const SizedBox(height:10),
        FilledButton.icon(
          onPressed:(){
            final item=_activeScan;
            if(item==null){_refreshInbox();return;}
            Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AttendanceStudentPage(
              uid:widget.accountUid,schoolId:widget.membership.schoolId,lessonId:item.lessonId,lessonTitle:item.lessonTitle,onHome:()=>_selectPage(0))))
              .then((_)=>_refreshInbox());
          },
          style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
          icon:const Icon(Icons.qr_code_scanner_rounded),label:Text('dashboardScan'.tr)),
      ])),
      const SizedBox(height:12),
    ],
    if (RestApiConfig.configured)
      SchoolSchedulePanel(refresh: _refresh, uid: widget.accountUid,
        schoolId: widget.membership.schoolId, role: widget.membership.role,
        todayOnly: true, schoolName: widget.schoolName,
        homeHeaderBuilder: (next, start, end, available) =>
          _homeOverview(p, next, start, end, available))
    else ...[
      _homeOverview(p, null, null, null, false),
      _connectionCard(p, Icons.calendar_today_outlined, 'dashboardScheduleUnavailable'.tr),
    ],
    const SizedBox(height:20),
    V2HomeSectionTitle(title:profileText('Cập nhật mới','Recent updates'),
      action:profileText('Tất cả','All'),onTap:_openInbox),
    V2Panel(child:Column(children:[
      if(_inbox==null||_inbox!.items.isEmpty)
        V2HomeUpdateRow(icon:Icons.notifications_none_rounded,
          title:_inbox==null?profileText('Chưa tải được thông báo','Notifications unavailable'):
            profileText('Chưa có cập nhật mới','No recent updates'),
          description:profileText('Mở thông báo để kiểm tra','Open notifications to check'),onTap:_openInbox)
      else for(var i=0;i<_inbox!.items.take(3).length;i++)...[
        if(i>0)Divider(height:1,color:p.border),
        V2HomeUpdateRow(icon:_inbox!.items[i].lessonChange?Icons.calendar_month_outlined:Icons.notifications_none_rounded,
          title:('inboxType_'+_inbox!.items[i].type).tr,
          description:[_inbox!.items[i].lessonTitle,DateFormat('dd/MM HH:mm').format(_inbox!.items[i].createdAt.toLocal())].where((v)=>v.isNotEmpty).join(' · '),
          onTap:_openInbox),
      ],
    ])),
    const SizedBox(height: 12),
  ];
  }

  Widget _homeOverview(AuthPalette p, ApiScheduleSession? next,
      DateTime? start, DateTime? end, bool available) {
    final canOpen = !_archived && _activeScan == null;
    final compact=WorkspaceLayout.compactOf(context);
    final gap=compact?10.0:14.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (available) ...[
        WorkspaceNextLessonCard(
          heading:_lecturer?profileText('Buổi dạy tiếp theo','Next lesson'):
            profileText('Buổi học tiếp theo','Next class'),
          title:next?.title??profileText('Không còn buổi học sắp tới hôm nay','No upcoming lessons today'),
          time:start!=null&&end!=null?'${DateFormat('HH:mm').format(start)} – ${DateFormat('HH:mm').format(end)} · ${profileText('Hôm nay','Today')}':null,
          room:next==null?null:[next.room,if(_lecturer)next.sectionCode].where((v)=>v.isNotEmpty).join(' · '),
          attendanceLabel:_lecturer?profileText('Mở điểm danh','Open attendance'):profileText('Quét QR','Scan QR'),
          status:next==null?null:_nextLessonStatus(next.startAt),
          attendanceIcon:_lecturer?Icons.qr_code_rounded:Icons.qr_code_scanner_rounded,
          scheduleLabel:profileText('Xem lịch','View timetable'),
          onAttendance:canOpen?()=>_selectPage(2):null,
          onSchedule:()=>_selectPage(1)),
        SizedBox(height:gap),
      ],
      if (canOpen&&!available) ...[
        WorkspaceActionCard(
          key: const Key('home-primary-attendance'),
          icon: _lecturer ? Icons.qr_code_rounded : Icons.qr_code_scanner_rounded,
          title: _lecturer ? 'attManage'.tr : 'dashboardScan'.tr,
          description: _lecturer
            ? profileText('Chọn buổi dạy để mở và quản lý phiên điểm danh.', 'Choose a lesson to open and manage attendance.')
            : profileText('Quét mã của giảng viên khi phiên điểm danh đang mở.', 'Scan your lecturer’s code during an active session.'),
          onTap: () => _selectPage(2), primary: true),
        SizedBox(height:gap),
      ],
      WorkspaceShortcutGroup(
        quickAccess:true,
        title: profileText('Truy cập nhanh','Quick access'),
        trailing: TextButton(onPressed: _openUtilities,
          child: Text(profileText('Tiện ích','Utilities'))),
        shortcuts: _quickShortcuts()),
      SizedBox(height:gap),
      Row(children: [
        Expanded(child: Text((_lecturer ? 'dashboardTeachingToday' : 'dashboardToday').tr,
          style: _sectionTitle(p))),
        TextButton(onPressed: () => _selectPage(1),
          child: Text('dashboardViewAll'.tr, style: TextStyle(color: p.accent, fontSize: 12))),
      ]),
      const SizedBox(height: 4),
    ]);
  }

  String? _nextLessonStatus(DateTime starts){
    final minutes=starts.difference(DateTime.now()).inMinutes;
    if(minutes<0)return null;
    return minutes<60?profileText('Còn $minutes phút','In $minutes min'):
      profileText('Sắp tới','Upcoming');
  }

  void _openImport(){
    if(!_hasInbox){_openDetail(profileText('Nhập lịch','Import schedule'),Icons.upload_file_outlined,
      profileText('Chưa kết nối dịch vụ nhập lịch.','Schedule import service is unavailable.'));return;}
    // The existing import workflow only publishes self-managed lessons; it
    // must never overwrite the official timetable without a school grant.
    Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>SmartTimetableImportPage(uid:widget.accountUid,
      initialSchool:widget.schoolName,initialTerm:widget.membership.independentTerm)));
  }

  WorkspaceShortcut _shortcut(IconData icon, String title, VoidCallback onTap, {Key? key}) =>
      WorkspaceShortcut(key: key, icon: icon, title: title, onTap: onTap);

  List<WorkspaceShortcut> _quickShortcuts() => [
    _shortcut(_lecturer?Icons.groups_outlined:Icons.calendar_month_outlined,
      _lecturer?profileText('Lớp học','Classes'):profileText('Lịch học','Timetable'),
      ()=>_selectPage(_lecturer?2:1)),
    if(_lecturer)_shortcut(Icons.upload_file_outlined,profileText('Nhập lịch','Import'),_openImport,key:const Key('home-import'))
    else _shortcut(Icons.event_note_outlined,profileText('Lịch thi','Exams'),(){
      if(!_hasInbox){_openDetail(profileText('Lịch thi','Exams'),Icons.event_note_outlined,'dashboardScheduleUnavailable'.tr);return;}
      Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
        widget.membership.independent?PersonalExamPage(uid:widget.accountUid):
        ExamCalendarPage(uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,schoolName:widget.schoolName)));
    }),
    if(_lecturer)_shortcut(Icons.event_busy_outlined,profileText('Báo nghỉ','Cancel lesson'),(){
      // Select an actual authorized teaching lesson before reporting a change.
      if(!_hasInbox){_openLeave();return;}
      Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TeachingSchedulePage(uid:widget.accountUid)));
    },key:const Key('home-lesson-change'))
    else _shortcut(Icons.bar_chart_rounded,profileText('Thống kê','Statistics'),()=>_selectPage(3)),
    _shortcut(Icons.smart_toy_outlined,'QIRI',(){
      if(_qiriAvailable){_openQiri();}else{_openDetail('QIRI',Icons.smart_toy_outlined,
        profileText('Trợ lý chưa kết nối dữ liệu.','Assistant data unavailable.'));}
    }),
  ];

  void _openUtilities() {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (context) {
      return V2UtilitiesPage(bottomNavigationBar:_detailNav(),role:widget.membership.role.tr,groups:[
    WorkspaceShortcutGroup(title: _lecturer ? profileText('Công cụ giảng dạy','Teaching tools') : profileText('Công cụ học tập','Academic tools'), shortcuts: [
    _shortcut(Icons.calendar_month_outlined,_scheduleTitle,(){
      Navigator.of(context).pop();_selectPage(1);
    }),
    _shortcut(Icons.bar_chart_rounded,profileText('Thống kê chuyên cần','Attendance statistics'),(){
      Navigator.of(context).pop();_selectPage(3);
    }),
    if(RestApiConfig.configured&&widget.accountUid.isNotEmpty&&
      ['student','lecturer'].contains(widget.membership.role))...[
      _shortcut(Icons.support_agent_rounded,profileText('Trợ lý QIRI','QIRI assistant'),
        _openQiri,key:const Key('academic-assistant')),
    ],
    if(RestApiConfig.configured&&widget.accountUid.isNotEmpty)...[
      if(widget.membership.independent)_shortcut(Icons.event_note_outlined,personalExamTitle,
        ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PersonalExamPage(uid:widget.accountUid))))
      else _shortcut(Icons.event_note_outlined,examCalendarTitle,()=>Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>ExamCalendarPage(uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,schoolName:widget.schoolName)))),
      _shortcut(Icons.campaign_outlined,announcementTitle,()=>Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>SchoolAnnouncementsPage(uid:widget.accountUid,schoolId:widget.membership.schoolId,
          role:widget.membership.role,schoolName:widget.schoolName)))),
    ],
    if(_hasInbox)_shortcut(Icons.warning_amber_outlined,profileText('Lịch cần kiểm tra','Schedule review'),()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TimetableReviewPage(uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role)))),
    if(_lecturer)_shortcut(Icons.upload_file_outlined,profileText('Nhập lịch','Import schedule'),_openImport),
    if(_lecturer&&RestApiConfig.configured&&widget.accountUid.isNotEmpty)...[
      _shortcut(Icons.calendar_month_outlined,'teachingScheduleTitle'.tr,()=>Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>TeachingSchedulePage(uid:widget.accountUid)))),
    ],
    if(widget.membership.independent&&_lecturer&&!_archived)...[
      _shortcut(Icons.calendar_month_outlined,'smartAppendLessons'.tr,()=>Navigator.of(context).push<bool>(MaterialPageRoute(
        builder:(_)=>SmartTimetableImportPage(uid:widget.accountUid,initialSchool:widget.membership.independentTerm!.schoolName,
          initialTerm:widget.membership.independentTerm)))),
      _shortcut(Icons.qr_code_2,'independentInvite'.tr,()=>Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>IndependentInvitePage(uid:widget.accountUid,classId:widget.membership.schoolId)))),
    ],
    _shortcut(Icons.event_busy_outlined, (_lecturer ? 'attLeaveRequests' : 'dashboardLeave').tr, _openLeave),
    ]),

            const SizedBox(height: 20),
            WorkspaceShortcutGroup(title: profileText('Hỗ trợ','Support'), shortcuts: [
              _shortcut(Icons.help_outline, 'onboardingTitle'.tr,
                () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => const OnboardingHelpPage()))),
              _shortcut(Icons.refresh, 'workspaceRefresh'.tr, () async {
                await _refresh.run();
                if (context.mounted) Navigator.of(context).pop();
              }),
              _shortcut(Icons.notifications_outlined, 'dashboardNotifications'.tr, _openInbox),
            ]),
          ]);
    }));
  }

  Widget _summaryCard(AuthPalette p) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(color: p.button, borderRadius: BorderRadius.circular(22)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text((_lecturer ? 'dashboardSessionSummary' : 'dashboardAttendanceRate').tr,
        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      const Text('—', style: TextStyle(color: Colors.white, fontSize: 42,
        height: 1.1, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Text('dashboardNoSchoolData'.tr, style: const TextStyle(color: Colors.white, height: 1.4)),
    ]),
  );

  Widget _connectionCard(AuthPalette p, IconData icon, String description) => _panel(
    p, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _tileIcon(p, icon),
      const SizedBox(width: 13),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('dashboardNotConnected'.tr, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(description, style: TextStyle(color: p.muted, height: 1.45)),
      ])),
    ]),
  );

  void _schoolLinks(){
    final route=ModalRoute.of(context);
    _openSettingsPage(V2SchoolLinksPage(uid:widget.accountUid,current:widget.membership,schoolName:widget.schoolName,
      bottomNavigationBar:_detailNav(selected:4),onSelectMembership:widget.onSelectMembership==null?null:(member){
        if(mounted&&route!=null){Navigator.of(context).popUntil((r)=>identical(r,route));widget.onSelectMembership!(member);}
      },onSwitchSchool:(){
        if(mounted&&route!=null){
          Navigator.of(context).popUntil((r)=>identical(r,route));
          widget.onSwitchSchool();
        }
      }));
  }
  Future<void> _confirmSignOut()async{
    if(widget.onSignOut!=null&&await confirmV2SignOut(context)&&mounted)widget.onSignOut!();
  }

  List<Widget> _account(AuthPalette p) => [
    _panel(p,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        CircleAvatar(radius:27,backgroundColor:p.accentSoft,child:Text(homeInitials(_name),style:TextStyle(color:p.accent,fontSize:21,fontWeight:FontWeight.w900))),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_name,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:20)),
          Text('${widget.membership.role.tr} · ${widget.schoolName}',style:TextStyle(color:p.muted,fontSize:13)),
          if(RestApiConfig.localDemo)Padding(padding:const EdgeInsets.only(top:4),child:V2Badge(label:profileText('Tài khoản demo','Demo account'),color:p.muted)),
        ])),
        if(_hasInbox)IconButton(key:const Key('profile-personal-qr'),tooltip:profileText('QR cá nhân','Personal QR'),
          onPressed:()=>_openSettingsPage(V2IdentityCodePage(uid:widget.accountUid,bottomNavigationBar:_detailNav(selected:4))),
          icon:const Icon(Icons.qr_code_2)),
      ]),
      if(_hasInbox)...[
        const Divider(height:26),
        OutlinedButton.icon(onPressed:()=>_openProfile(UserProfileMode.profile),
          icon:const Icon(Icons.person_outline),label:Text(profileText('Xem hồ sơ','View profile'))),
      ],
    ])),
    const SizedBox(height:20),
    WorkspaceMenuGroup(title:profileText('Tài khoản','Account'),children:[
      if(_hasInbox)WorkspaceMenuRow(icon:Icons.person_outline,title:profileText('Quản lý tài khoản','Manage account'),
        subtitle:profileText('Hồ sơ, mã người dùng, phiên','Profile, account ID, session'),
        key:const Key('account-manage-v2'),onTap:()=>_openSettingsPage(V2AccountManagePage(uid:widget.accountUid,
          onProfile:()=>_openProfile(UserProfileMode.profile),onSecurity:()=>_openProfile(UserProfileMode.security),
          onPassword:()=>_openProfile(UserProfileMode.password),bottomNavigationBar:_detailNav(selected:4),
          onDeletion:()=>_openSettingsPage(AccountLifecyclePage(uid:widget.accountUid)),onSignOut:widget.onSignOut))),
      WorkspaceMenuRow(key:const Key('account-switch-school'),icon:Icons.school_outlined,
        title:profileText('Trường và lớp của tôi','My schools and classes'),subtitle:profileText('Đổi trường hoặc xem lớp tự quản','Switch schools or view self-managed classes'),
        onTap:_hasInbox?_schoolLinks:widget.onSwitchSchool),
      if(_hasInbox)WorkspaceMenuRow(icon:Icons.shield_outlined,title:profileText('Bảo mật','Security'),
        subtitle:profileText('Mật khẩu và khóa ứng dụng','Password and app lock'),onTap:()=>_openProfile(UserProfileMode.security)),
    ]),
    const SizedBox(height:20),
    WorkspaceMenuGroup(title:profileText('Cài đặt','Settings'),children:[
      if(_hasInbox)WorkspaceMenuRow(icon:Icons.notifications_outlined,title:profileText('Thông báo và âm thanh','Notifications and sound'),
        subtitle:profileText('Tùy chỉnh nhắc theo lịch','Customize schedule reminders'),onTap:_openNotificationSettings),
      if(Get.isRegistered<ThemeController>()||Get.isRegistered<LocaleController>())
        WorkspaceMenuRow(icon:Icons.light_mode_outlined,title:profileText('Giao diện và ngôn ngữ','Appearance and language'),
          subtitle:profileText('Sáng, tối, cỡ chữ','Light, dark, text size'),onTap:()=>_openSettingsPage(const V2AppearancePage())),
      if(_qiriAvailable)WorkspaceMenuRow(key:const Key('qiri-settings'),icon:Icons.smart_toy_outlined,
        title:profileText('Trợ lý QIRI','QIRI assistant'),subtitle:profileText('Cài đặt trợ lý','Assistant settings'),
        onTap:()=>_openSettingsPage(V2QiriSettingsPage(enabled:_qiriEnabled,onChanged:_setQiri,onOpen:_openQiri,onResetPosition:_resetQiri,onClearHistory:_conversation.clear,bottomNavigationBar:_detailNav(selected:4)))),
      WorkspaceMenuRow(icon:Icons.grid_view_outlined,title:profileText('Tiện ích','Utilities'),subtitle:profileText('Công cụ theo vai trò','Role-based tools'),onTap:_openUtilities),
    ]),
    const SizedBox(height:20),
    WorkspaceMenuGroup(title:profileText('Hỗ trợ','Support'),children:[
      WorkspaceMenuRow(icon:Icons.help_outline,title:profileText('Trợ giúp & góp ý','Help and feedback'),subtitle:profileText('Hướng dẫn và gửi phản hồi','Guidance and feedback'),
        onTap:()=>_openSettingsPage(V2SupportPage(bottomNavigationBar:_detailNav(selected:4)))),
      WorkspaceMenuRow(icon:Icons.settings_outlined,title:profileText('Cài đặt khác','Other settings'),subtitle:profileText('Quyền riêng tư và phiên bản','Privacy and version'),
        onTap:()=>_openSettingsPage(V2OtherSettingsPage(bottomNavigationBar:_detailNav(selected:4)))),
    ]),
    if(widget.onSignOut!=null)...[
      const SizedBox(height:12),
      OutlinedButton.icon(key:const Key('dashboard-sign-out'),style:OutlinedButton.styleFrom(foregroundColor:V2Design.of(context).danger),
        onPressed:_confirmSignOut,icon:const Icon(Icons.logout_rounded),label:Text('signOut'.tr)),
    ],
  ];

  void _openSettingsPage(Widget page)=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page));

  Widget _panel(AuthPalette p, {required Widget child}) => V2Panel(
    padding: EdgeInsets.all(WorkspaceLayout.compactOf(context)?12:V2Design.cardPadding),
    child:child,
  );

  Widget _tileIcon(AuthPalette p, IconData icon) => Container(
    width: 44, height: 44, alignment: Alignment.center,
    decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
    child: Icon(icon, color: p.accent, size: 23),
  );

  Widget _actionTile(AuthPalette p, IconData icon, String label, VoidCallback onTap, {Key? key}) =>
      WorkspaceActionCard(key: key, icon: icon, title: label, onTap: onTap);

  void _openLeave() {
    if (RestApiConfig.configured && widget.accountUid.isNotEmpty) {
      Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>LeaveRequestsPage(
        uid:widget.accountUid,schoolId:widget.membership.schoolId,role:widget.membership.role,schoolName:widget.schoolName,independentTerm:widget.membership.academicTerm)));
    } else {
      _openDetail('dashboardLeave'.tr,Icons.event_busy_outlined,'dashboardLeaveUnavailable'.tr);
    }
  }

  void _openDetail(String title, IconData icon, String description) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (context) {
      final p = AuthPalette.of(context);
      return Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(backgroundColor: p.background, foregroundColor: p.ink,
          leading: const BackButton(key: Key('dashboard-detail-back')),
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis)),
        body: SafeArea(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text(widget.schoolName, style: TextStyle(color: p.muted)),
            const SizedBox(height: 16),
            _connectionCard(p, icon, description),
          ]),
        ))),
      );
    }));
  }
}
