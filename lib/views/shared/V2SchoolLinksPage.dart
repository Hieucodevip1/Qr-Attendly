import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/services/SchoolMembershipService.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/MembershipRequestService.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/IndependentClassesPage.dart';
import 'package:qr_attendly/views/shared/SmartTimetableImportPage.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

class V2SchoolLinksPage extends StatefulWidget{
  const V2SchoolLinksPage({super.key,required this.uid,required this.current,required this.schoolName,
    required this.onSwitchSchool,this.onSelectMembership,this.bottomNavigationBar});
  final String uid,schoolName;
  final SchoolMembership current;
  final VoidCallback onSwitchSchool;
  final ValueChanged<SchoolMembership>? onSelectMembership;
  final Widget? bottomNavigationBar;
  @override State<V2SchoolLinksPage> createState()=>_V2SchoolLinksState();
}
class _V2SchoolLinksState extends State<V2SchoolLinksPage>{
  late Future<List<({SchoolMembership member,String name})>> _other=_schools();
  Future<List<({SchoolMembership member,String name})>> _schools()async{
    final list=await SchoolMembershipService.listMine(widget.uid);
    final catalogue=await OrgService.fetchSchools();
    requireAttendanceAccount(widget.uid);
    final names={for(final s in catalogue)s.id:s.name};
    return [for(final m in list)if(!m.independent&&m.id!=widget.current.id)(member:m,name:names[m.schoolId]??m.schoolId)];
  }
  Future<void> _link()async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_V2LinkSchoolPage(uid:widget.uid,bottomNavigationBar:widget.bottomNavigationBar)));
    if(mounted)setState(()=>_other=_schools());
  }
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Scaffold(appBar:AppBar(title:Text(homeText('Trường và lớp của tôi','My schools and classes'))),
      bottomNavigationBar:widget.bottomNavigationBar,body:WorkspaceDetailList(maxWidth:620,children:[
        Text(homeText('Trường và lớp','Schools and classes'),style:TextStyle(color:p.ink,fontSize:25,fontWeight:FontWeight.w800)),
        Text(homeText('Quản lý liên kết trong một tài khoản.','Manage links in one account.'),style:TextStyle(color:p.muted)),
        const SizedBox(height:16),
        V2Panel(child:V2Heading(title:widget.schoolName,
          subtitle:'${widget.current.role.tr} · ${widget.current.independent?homeText('Lớp tự quản','Self-managed class'):homeText('Đã liên kết','Linked')}',
          leading:const V2IconBox(icon:Icons.business_outlined,size:40),
          trailing:V2Badge(label:homeText('Đang dùng','Current'),color:p.success))),
        const SizedBox(height:12),
        FutureBuilder<List<({SchoolMembership member,String name})>>(future:_other,builder:(context,snap){
          if(snap.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          if(snap.hasError)return V2DataState(icon:Icons.cloud_off_outlined,title:homeText('Chưa tải được các trường khác','Unable to load other schools'),actionLabel:homeText('Thử lại','Retry'),onAction:()=>setState(()=>_other=_schools()));
          return Column(children:[
            for(final row in snap.data??[])Padding(padding:const EdgeInsets.only(bottom:8),child:V2Panel(
              onTap:()=>widget.onSelectMembership!=null?widget.onSelectMembership!(row.member):widget.onSwitchSchool(),
              child:V2Heading(title:row.name,subtitle:row.member.role.tr,leading:const V2IconBox(icon:Icons.business_outlined),trailing:const Icon(Icons.chevron_right)))),
          ]);
        }),
        FilledButton.icon(onPressed:_link,icon:const Icon(Icons.add),
          label:Text(homeText('Tìm / liên kết trường','Find / link school'))),
        const SizedBox(height:8),
        OutlinedButton.icon(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>V2IndependentClassesPage(
          uid:widget.uid,schoolName:widget.current.independent?'':widget.schoolName,onSwitchSchool:widget.onSwitchSchool,onSelectMembership:widget.onSelectMembership,bottomNavigationBar:widget.bottomNavigationBar))),
          icon:const Icon(Icons.groups_outlined),label:Text(homeText('Quản lý lớp tự quản','Manage self-managed classes'))),
        const SizedBox(height:8),
        TextButton(onPressed:widget.onSwitchSchool,child:Text(homeText('Đổi trường hoặc về tài khoản cá nhân','Switch school or return to personal account'))),
        V2Notice(title:homeText('Quyền theo từng phạm vi','Scoped permissions'),
          message:homeText('Việc liên kết trường không tự cấp quyền quản trị.','Linking a school does not grant administrative permissions.')),
      ]));
  }
}

class V2IndependentClassesPage extends StatefulWidget{
  const V2IndependentClassesPage({super.key,required this.uid,required this.schoolName,required this.onSwitchSchool,this.onSelectMembership,this.bottomNavigationBar});
  final String uid,schoolName;
  final VoidCallback onSwitchSchool;
  final ValueChanged<SchoolMembership>? onSelectMembership;
  final Widget? bottomNavigationBar;
  @override State<V2IndependentClassesPage> createState()=>_V2IndependentClassesState();
}
class _V2IndependentClassesState extends State<V2IndependentClassesPage>{
  late Future<List<SchoolMembership>> _future=SchoolMembershipService.listMine(widget.uid);
  void _reload()=>setState(()=>_future=SchoolMembershipService.listMine(widget.uid));
  Future<void> _open(Widget page)async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>page));
    if(mounted)_reload();
  }
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Scaffold(appBar:AppBar(title:Text(homeText('Lớp tự quản','Self-managed classes'))),
      bottomNavigationBar:widget.bottomNavigationBar,body:WorkspaceDetailList(maxWidth:620,children:[
        Text(homeText('Lớp tự quản','Self-managed classes'),style:TextStyle(color:p.ink,fontSize:25,fontWeight:FontWeight.w800)),
        Text(homeText('Tạo và tham gia lớp mà không cần liên kết trường.','Create and join classes without linking a school.'),style:TextStyle(color:p.muted)),
        const SizedBox(height:14),
        Row(children:[
          Expanded(child:FilledButton.icon(onPressed:()=>_open(CreateIndependentClassPage(uid:widget.uid,initialSchool:widget.schoolName,bottomNavigationBar:widget.bottomNavigationBar)),
            icon:const Icon(Icons.add),label:Text(homeText('Tạo lớp','Create')))),
          const SizedBox(width:8),
          Expanded(child:OutlinedButton.icon(onPressed:()=>_open(JoinIndependentClassPage(uid:widget.uid,bottomNavigationBar:widget.bottomNavigationBar)),
            icon:const Icon(Icons.link),label:Text(homeText('Tham gia lớp','Join')))),
        ]),
        const SizedBox(height:18),
        FutureBuilder<List<SchoolMembership>>(future:_future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          if(snapshot.hasError)return V2DataState(icon:Icons.cloud_off_outlined,title:homeText('Không tải được lớp tự quản','Unable to load classes'),
            error:true,actionLabel:homeText('Thử lại','Retry'),onAction:_reload);
          final items=(snapshot.data??[]).where((r)=>r.independent).toList();
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            for(final owner in [true,false])...[
              V2HomeSectionTitle(title:owner?homeText('Lớp tôi quản lý','Classes I manage'):homeText('Lớp tôi tham gia','Classes I joined')),
              const SizedBox(height:10),
              if(!items.any((m)=>m.lecturer==owner))V2DataState(icon:Icons.groups_outlined,title:homeText('Chưa có lớp','No classes yet')),
              for(final row in items.where((m)=>m.lecturer==owner))...[
                V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  V2Heading(title:row.independentTerm!.title,
                    subtitle:'${'independentDisclaimer'.tr} · ${row.independentTerm!.academicYear}',
                    leading:const V2IconBox(icon:Icons.menu_book_outlined,size:40),
                    trailing:V2Badge(label:row.independentTerm!.archived?'independentArchived'.tr:owner?homeText('Tự quản','Managed'):homeText('Thành viên','Member'))),
                  if(owner&&!row.independentTerm!.archived)...[
                    const SizedBox(height:12),
                    FilledButton.tonalIcon(onPressed:()=>_open(IndependentInvitePage(uid:widget.uid,classId:row.schoolId)),
                      icon:const Icon(Icons.person_add_alt_1),label:Text(homeText('Mời thành viên','Invite members'))),
                  ],
                  TextButton(onPressed:()=>widget.onSelectMembership!=null?widget.onSelectMembership!(row):widget.onSwitchSchool(),child:Text(homeText('Mở lớp','Open class'))),
                ])),
                const SizedBox(height:10),
              ],
              const SizedBox(height:10),
            ],
          ]);
        }),
        OutlinedButton.icon(onPressed:()=>_open(SmartTimetableImportPage(uid:widget.uid,initialSchool:widget.schoolName)),
          icon:const Icon(Icons.upload_file_outlined),label:Text(homeText('Nhập thời khóa biểu','Import timetable'))),
        TextButton.icon(onPressed:_reload,icon:const Icon(Icons.refresh),label:Text(homeText('Làm mới danh sách','Refresh list'))),
      ]));
  }
}

class _V2LinkSchoolPage extends StatefulWidget{
  const _V2LinkSchoolPage({required this.uid,this.bottomNavigationBar});
  final String uid;
  final Widget? bottomNavigationBar;
  @override State<_V2LinkSchoolPage> createState()=>_V2LinkSchoolState();
}
class _V2LinkSchoolState extends State<_V2LinkSchoolPage>{
  late Future<List<SchoolInfo>> _catalogue=OrgService.fetchSchools();
  String selected='',role='student';
  bool busy=false;
  String? feedback;
  Future<void> _request()async{
    if(busy||selected.isEmpty)return;
    setState((){busy=true;feedback=null;});
    try{
      requireAttendanceAccount(widget.uid);
      final id=SchoolMembershipRequest(schoolId:selected,requestedRole:role);
      final memberships=await SchoolMembershipService.listMine(widget.uid);
      requireAttendanceAccount(widget.uid);
      if(memberships.any((m)=>m.id==id.id))throw StateError('Existing membership');
      await MembershipRequestService.submit(id);
      requireAttendanceAccount(widget.uid);
      if(mounted)setState(()=>feedback=homeText('Đã gửi yêu cầu. Chờ nhà trường xác minh.','Request submitted. Await school verification.'));
    }catch(_){if(mounted)setState(()=>feedback=homeText('Không gửi được yêu cầu hoặc đã tồn tại.','Request unavailable or already exists.'));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(homeText('Tìm / liên kết trường','Find / link school'))),
    bottomNavigationBar:busy?null:widget.bottomNavigationBar,body:WorkspaceDetailList(maxWidth:620,children:[
      V2Notice(title:homeText('Liên kết trường','Link a school'),message:homeText('Chọn trường và vai trò; nhà trường xác minh yêu cầu trước khi cấp quyền.','Choose a school and role; the school verifies requests before granting access.')),
      const SizedBox(height:14),
      FutureBuilder<List<SchoolInfo>>(future:_catalogue,builder:(context,snap){
        if(snap.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
        if(snap.hasError)return V2DataState(icon:Icons.cloud_off_outlined,title:homeText('Không tải được trường','Unable to load schools'),
          actionLabel:homeText('Thử lại','Retry'),onAction:()=>setState(()=>_catalogue=OrgService.fetchSchools()),error:true);
        return AuthSchoolField(schools:snap.data??[],selectedId:selected,enabled:!busy,onChanged:(v)=>setState(()=>selected=v??''));
      }),
      const SizedBox(height:14),
      Text(homeText('Vai trò','Role')),const SizedBox(height:7),
      DropdownButtonFormField<String>(value:role,items:[for(final r in ['student','lecturer'])DropdownMenuItem(value:r,child:Text(r.tr))],
        onChanged:busy?null:(v)=>setState(()=>role=v??'student')),
      const SizedBox(height:12),
      FilledButton(onPressed:busy||selected.isEmpty?null:_request,child:Text(homeText('Gửi yêu cầu liên kết','Request membership'))),
      if(feedback!=null)V2Notice(message:feedback!),
    ]));
}
