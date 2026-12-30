import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/views/shared/PasswordUpdateDialog.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/PhoneAccountRecovery.dart';
import 'package:qr_attendly/views/shared/InitialDemoPasswordPage.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

Map<String,dynamic> _map(dynamic v)=>v is Map?Map<String,dynamic>.from(v):{};
List<Map<String,dynamic>> _maps(dynamic v)=>v is List?v.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList():[];
String _label(String key)=>({
 'displayName':profileText('Họ và tên','Full name'),'memberCode':profileText('Mã sinh viên / giảng viên','Member ID'),
 'contactEmail':profileText('Email liên hệ (tự khai)','Contact email (self-reported)'),
 'contactPhone':profileText('Số điện thoại liên hệ (tự khai)','Contact phone (self-reported)'),
 'faculty':profileText('Khoa / bộ môn','Faculty / department'),'major':profileText('Ngành','Major'),
 'classCode':profileText('Lớp','Class'),'cohort':profileText('Khóa','Cohort'),'trainingMode':profileText('Hình thức đào tạo','Training mode'),
 'degree':profileText('Học vị','Degree'),'academicRank':profileText('Học hàm','Academic rank'),
 'employmentType':profileText('Hình thức công tác','Employment type'),
})[key]??key;

enum UserProfileMode { combined, profile, security }

class UserProfilePage extends StatefulWidget{
 final String uid;
 final UserProfileMode mode;
 const UserProfilePage({super.key,required this.uid,this.mode=UserProfileMode.combined});
 @override State<UserProfilePage> createState()=>_UserProfilePageState();
}
class _UserProfilePageState extends State<UserProfilePage>{
 Map<String,dynamic>? _data;bool _busy=false,_messageSuccess=false;String _error='';
 final _name=TextEditingController(),_email=TextEditingController(),_phone=TextEditingController();
 List<Map<String,dynamic>> _affiliations=[];
 @override void initState(){super.initState();_load();}
 @override void dispose(){_name.dispose();_email.dispose();_phone.dispose();super.dispose();}
 void _message(String text,{bool success=false}){if(mounted)setState((){_error=text;_messageSuccess=success;});}
 Future<void> _load()async{
   if(_busy)return;setState((){_busy=true;_error='';});
   QrApiClient? client;
   try{
     client=attendanceClient(widget.uid);
     final result=await client.profile();requireAttendanceAccount(widget.uid);
     if(!mounted)return;
     final personal=_map(result['personal']),identity=_map(result['identity']);
     setState((){
      _data=result;_name.text=(personal['displayName']??identity['displayName']??'').toString();
      _email.text=(personal['contactEmail']??'').toString();_phone.text=(personal['contactPhone']??'').toString();
      _affiliations=_maps(personal['affiliations']);
     });
   }catch(_){_message(profileText('Không tải được hồ sơ.','Unable to load profile.'));}
   finally{client?.close();if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _save()async{
   if(_busy)return;setState(()=>_busy=true);final client=attendanceClient(widget.uid);
   try{
     final result=await client.profile(changes:{'displayName':_name.text.trim(),'contactEmail':_email.text.trim(),'contactPhone':_phone.text.trim(),
       'affiliations':_affiliations,'onboardingComplete':true});
     requireAttendanceAccount(widget.uid);
     if(mounted)setState((){_data=result;_messageSuccess=true;_error=profileText('Đã lưu hồ sơ.','Profile saved.');});
   }catch(_){_message(profileText('Không lưu được. Kiểm tra thông tin.','Unable to save. Check the fields.'));}
   finally{client.close();if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _affiliation([int? index])async{
   final value=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_AffiliationDialog(initial:index==null?{}:_affiliations[index]));
   if(!mounted||value==null)return;
   setState((){if(index==null)_affiliations.add(value);else _affiliations[index]=value;});
 }
 Future<void> _linkSchool()async{
   List<SchoolInfo> schools;
   try{schools=(await OrgService.fetchSchools()).where(schoolSsoSupported).toList();}
   catch(_){_message(profileText('Không tải được trường.','School catalogue unavailable.'));return;}
   if(!mounted)return;
   String selected='';
   final school=await showDialog<SchoolInfo>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
     title:Text(profileText('Liên kết trường đã tích hợp','Link integrated school')),
     content:SizedBox(width:380,child:schools.isEmpty?Text(profileText('Chưa có trường hỗ trợ SSO.','No school SSO is configured.')):
       AuthSchoolField(schools:schools,selectedId:selected,onChanged:(v)=>update(()=>selected=v??''))),
     actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('cancel'.tr)),
       FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(ctx,schools.firstWhere((s)=>s.id==selected)),child:Text(profileText('Xác thực','Verify')))])));
   if(school==null||!mounted)return;
   setState(()=>_busy=true);
   try{
     requireAttendanceAccount(widget.uid);final u=FirebaseAuth.instance.currentUser!;
     final provider=OAuthProvider(school.authProviderId);
     if(!u.providerData.any((p)=>p.providerId==school.authProviderId)){
       final result=kIsWeb?await u.linkWithPopup(provider):await u.linkWithProvider(provider);
       if(result.user?.uid!=widget.uid)throw StateError('Account changed');
     }else{
       // A previously linked provider is still proven by the refreshed token.
       await (kIsWeb?u.reauthenticateWithPopup(provider):u.reauthenticateWithProvider(provider));
     }
     requireAttendanceAccount(widget.uid);
     final client=attendanceClient(widget.uid);
     try{await client.linkSchoolIdentity(school.id);}finally{client.close();}
     _message(profileText('Đã liên kết trường.','School linked.'),success:true);
   }catch(_){_message(profileText('Không liên kết được. Nếu tài khoản trường đã gắn với tài khoản khác, liên hệ nhà trường; dữ liệu cũ không bị gộp.','Link unavailable. If already bound to another account, contact the school; no data has been merged.'));}
   finally{if(mounted)setState(()=>_busy=false);}
   if(mounted)await _load();
 }
 Future<void> _changePassword()async{
   if(_busy)return;
   final current=FirebaseAuth.instance.currentUser;
   if(current==null||current.uid!=widget.uid||!current.providerData.any((p)=>p.providerId=='password')||current.email==null){
     _message('authPasswordUnavailable'.tr);return;
   }
   final changed=await showDialog<bool>(context:context,barrierDismissible:false,
     builder:(_)=>PasswordUpdateDialog(
       title:'authChangePassword'.tr,action:'authChangePassword'.tr,needsCurrent:true,
       submit:(old,next)async{
         requireAttendanceAccount(widget.uid);
         final result=await current.reauthenticateWithCredential(
           EmailAuthProvider.credential(email:current.email!,password:old!));
         requireAttendanceAccount(widget.uid);
         if(result.user?.uid!=widget.uid)throw StateError('Account changed');
         await current.updatePassword(next);
         requireAttendanceAccount(widget.uid);
       },
     ));
   if(mounted&&changed==true)_message('authPasswordChanged'.tr,success:true);
 }
 Future<void> _linkGoogle()async{
   if(_busy||RestApiConfig.localDemo)return;
   setState(()=>_busy=true);
   try{
     requireAttendanceAccount(widget.uid);final user=FirebaseAuth.instance.currentUser!;
     final provider=GoogleAuthProvider()..setCustomParameters({'prompt':'select_account'});
     final result=kIsWeb?await user.linkWithPopup(provider):await user.linkWithProvider(provider);
     if(result.user?.uid!=widget.uid)throw StateError('Account changed');
     await user.getIdToken(true);
   }catch(_){_message(profileText('Không liên kết được Google. Tài khoản đã thuộc người dùng khác sẽ không được gộp.','Google link unavailable. Accounts already bound elsewhere will not be merged.'));}
   finally{if(mounted)setState(()=>_busy=false);}
   if(mounted)await _load();
 }
 Future<void> _resetWithGoogle()async{
   if(_busy||RestApiConfig.localDemo)return;
   final changed=await showDialog<bool>(context:context,barrierDismissible:false,
     builder:(_)=>PasswordUpdateDialog(
       title:profileText('Đặt mật khẩu mới qua Google','Reset password through Google'),
       action:profileText('Xác minh Google','Verify Google'),needsCurrent:false,
       submit:(_,password)async{
         requireAttendanceAccount(widget.uid);final user=FirebaseAuth.instance.currentUser!;
         if(!user.providerData.any((p)=>p.providerId=='google.com')||
            !user.providerData.any((p)=>p.providerId=='password'))throw StateError('Recovery not linked');
         final provider=GoogleAuthProvider()..setCustomParameters({'prompt':'select_account'});
         final result=kIsWeb?await user.reauthenticateWithPopup(provider):await user.reauthenticateWithProvider(provider);
         if(result.user?.uid!=widget.uid)throw StateError('Account changed');
         requireAttendanceAccount(widget.uid);
         await user.updatePassword(password);
         requireAttendanceAccount(widget.uid);
       },
     ));
   if(mounted&&changed==true)_message('authPasswordChanged'.tr,success:true);
 }
 Future<void> _linkPhone()async{
   final result=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>PhoneAccountRecovery(linkUid:widget.uid)));
   if(result==true&&mounted)await _load();
 }
 @override Widget build(BuildContext context){
   final data=_data,identity=_map(data?['identity']),recovery=_map(data?['recovery']);
   return Scaffold(appBar:AppBar(title:Text(widget.mode==UserProfileMode.security?profileText('Bảo mật và khôi phục','Security and recovery'):profileText('Thông tin cá nhân','Personal profile'))),body:
     data==null&&_busy?const Center(child:CircularProgressIndicator()):WorkspaceDetailList(children:[
       if(data==null)...[Text(_error),FilledButton(onPressed:_busy?null:_load,child:Text(profileText('Thử lại','Retry')))]else...[
       if(data['mustChangePassword']==true)...[
         Text(profileText('Đổi mật khẩu ban đầu trước.','Change the initial password first.')),
         FilledButton(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:widget.uid,minimumLength:demoInitialPasswordMinimum(data['initialPasswordMinLength'],localDemo:RestApiConfig.localDemo)))),
           child:Text(profileText('Đổi mật khẩu','Change password'))),
       ]else...[
       WorkspaceScopeHeader(icon: Icons.person_outline_rounded,
         title: (identity['displayName']??'').toString().trim().isNotEmpty
             ? identity['displayName'].toString() : profileText('Tài khoản của bạn','Your account'),
         scope: identity['email']?.toString()??''),
       const SizedBox(height: 16),
       if(widget.mode!=UserProfileMode.security)...[
       WorkspaceDetailSection(title: profileText('Thông tin liên hệ','Contact details'), children: [
         Align(alignment: Alignment.centerLeft, child: CircleAvatar(radius:28,
           backgroundImage:(identity['photoUrl']??'').toString().isNotEmpty?NetworkImage(identity['photoUrl'].toString()):null,
           child:(identity['photoUrl']??'').toString().isEmpty?const Icon(Icons.person):null)),
         const SizedBox(height: 12),
         for(final f in {'displayName':_name,'contactEmail':_email,'contactPhone':_phone}.entries)
           Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:f.value,enabled:!_busy,
             decoration:InputDecoration(labelText:_label(f.key)))),
       ]),
       WorkspaceDetailSection(title: profileText('Hồ sơ trường chính thức — chỉ đọc','Official school profiles — read-only'), children: [
       if (_maps(data['official']).isEmpty)
         Text(profileText('Chưa có hồ sơ do trường xác thực.','No verified school profile yet.')),
       for(final row in _maps(data['official']))Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
         Text('${row['schoolName']??''} · ${row['role'].toString().tr}'),
         Text(row['demo']==true?profileText('Đã xác thực trong demo','Demo verified'):profileText('Đã xác thực','Verified')),
         for(final f in _map(row['profile']).entries)if(f.value.toString().isNotEmpty)Text('${_label(f.key)}: ${f.value}'),
         for(final c in _maps(row['courses']))ListTile(contentPadding:EdgeInsets.zero,title:Text(c['title'].toString()),
           subtitle:Text(c['scheduleStatus']=='not_scheduled'?profileText('Chưa xếp lịch','Not scheduled'):
            c['scheduleStatus']=='pending_review'?profileText('Trùng lịch — chờ kiểm tra','Conflict — pending review'):profileText('Đã xếp lịch','Scheduled'))),
       ]))),
       ]),
       WorkspaceDetailSection(title: profileText('Trường tự khai','Self-reported affiliations'), children: [
       Text(profileText('Thông tin tự khai không cấp quyền sử dụng dữ liệu trường.','Self-reported information does not grant access to school data.')),
       const SizedBox(height: 8),
       for(var i=0;i<_affiliations.length;i++)ListTile(title:Text(_affiliations[i]['schoolName'].toString()),
         subtitle:Text(profileText('Chưa xác thực','Unverified')),onTap:_busy?null:()=>_affiliation(i),
         trailing:IconButton(onPressed:_busy?null:()=>setState(()=>_affiliations.removeAt(i)),icon:const Icon(Icons.delete_outline))),
       OutlinedButton.icon(onPressed:_busy||_affiliations.length>=10?null:()=>_affiliation(),icon:const Icon(Icons.add),label:Text(profileText('Thêm trường / hồ sơ tự khai','Add affiliation'))),
       ]),
       FilledButton.icon(onPressed:_busy?null:_save,icon:const Icon(Icons.save_outlined),
         label:Text(profileText('Lưu thông tin','Save profile'))),
       const SizedBox(height: 10),
       if(!StagingConfig.enabled&&!RestApiConfig.localDemo)OutlinedButton.icon(onPressed:_busy?null:_linkSchool,icon:const Icon(Icons.link),label:Text(profileText('Liên kết tài khoản trường','Link school account'))),
       const SizedBox(height: 16),
       ],
       if(widget.mode!=UserProfileMode.profile)WorkspaceDetailSection(title: profileText('Bảo mật và khôi phục','Security and recovery'), children: [
       Text(recovery['emailVerified']==true?profileText('Email đăng nhập đã xác thực','Verified sign-in email'):profileText('Chưa có email khôi phục đã xác thực','No verified recovery email')),
       if(recovery['passwordProvider']==false)Text(profileText('Mật khẩu trường do nhà trường quản lý; dùng cổng khôi phục của trường.','School passwords are managed by the school identity provider.')),
       Text(recovery['phoneVerified']==true?profileText('Điện thoại đã xác thực','Verified recovery phone'):profileText('Điện thoại chưa xác thực','Phone not verified')),
       if(data['initialPasswordPending']==true&&RestApiConfig.localDemo)...[
         if(GetStorage().read(passwordReminderKey(widget.uid))!=false)
           Text(profileText('Bạn vẫn đang dùng mật khẩu mặc định của demo.','You still have the initial demo password.')),
         if(data['canDeferPassword']==true) SwitchListTile(
           contentPadding:EdgeInsets.zero,
           value:GetStorage().read(passwordReminderKey(widget.uid))!=false,
           title:Text('authOptionalReminder'.tr),subtitle:Text('authReminderLimit'.tr),
           onChanged:_busy?null:(value)async{
             if(FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
             try{await GetStorage().write(passwordReminderKey(widget.uid),value);if(mounted)setState((){});}
             catch(_){_message('workspaceActionFailed'.tr);}
           },
         ),
         OutlinedButton(onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:widget.uid,minimumLength:demoInitialPasswordMinimum(data['initialPasswordMinLength'],localDemo:RestApiConfig.localDemo)))),
           child:Text(profileText('Đổi mật khẩu mặc định','Change initial password'))),
       ]else if(recovery['passwordProvider']==true)OutlinedButton(onPressed:_busy?null:_changePassword,child:Text(profileText('Đổi mật khẩu','Change password'))),
       if(!StagingConfig.enabled&&!RestApiConfig.localDemo&&recovery['googleLinked']!=true)OutlinedButton(onPressed:_busy?null:_linkGoogle,child:Text(profileText('Liên kết Gmail / Google','Link Google account'))),
       if(!StagingConfig.enabled&&!RestApiConfig.localDemo&&recovery['googleLinked']==true&&recovery['passwordProvider']==true)
         OutlinedButton(onPressed:_busy?null:_resetWithGoogle,child:Text(profileText('Đặt lại mật khẩu bằng Google','Reset password using Google'))),
       if(!StagingConfig.enabled&&recovery['phoneVerified']!=true&&recovery['passwordProvider']==true)OutlinedButton(onPressed:_busy?null:_linkPhone,child:Text(profileText('Xác minh điện thoại','Verify recovery phone'))),
       ]),
       ],if(_error.isNotEmpty)AuthInlineFeedback(message:_error,success:_messageSuccess,
         onDismiss:()=>setState(()=>_error='')),if(_busy)const LinearProgressIndicator(),
       ]
     ]));
 }
}

class _AffiliationDialog extends StatefulWidget{
 final Map<String,dynamic> initial;
 const _AffiliationDialog({required this.initial});
 @override State<_AffiliationDialog> createState()=>_AffiliationDialogState();
}
class _AffiliationDialogState extends State<_AffiliationDialog>{
 late final Map<String,TextEditingController> fields={for(final key in ['schoolName','memberCode','faculty','major','classCode','cohort','trainingMode','employmentType'])
    key:TextEditingController(text:widget.initial[key]?.toString()??'')};
 late String role=widget.initial['role']=='lecturer'?'lecturer':'student';
 late String schoolId=widget.initial['schoolId']?.toString()??'',degree=widget.initial['degree']?.toString()??'',rank=widget.initial['academicRank']?.toString()??'';
 late final Future<List<SchoolInfo>> schools=OrgService.fetchSchools();
 @override void dispose(){for(final c in fields.values)c.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>AlertDialog(title:Text(profileText('Thông tin trường','School information')),
   content:SizedBox(width:400,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
     FutureBuilder<List<SchoolInfo>>(future:schools,builder:(context,snap)=>snap.hasData?AuthSchoolField(schools:snap.data!,selectedId:schoolId,onChanged:(v){
       final items=snap.data!.where((s)=>s.id==v);if(items.isNotEmpty)setState((){schoolId=v??'';fields['schoolName']!.text=items.first.name;});
     }):const SizedBox.shrink()),
     TextField(controller:fields['schoolName'],onChanged:(_)=>schoolId='',decoration:InputDecoration(labelText:profileText('Tên trường (có thể nhập thủ công)','School name (manual allowed)'))),
     DropdownButtonFormField<String>(value:role,items:[DropdownMenuItem(value:'student',child:Text('student'.tr)),DropdownMenuItem(value:'lecturer',child:Text('lecturer'.tr))],
       onChanged:(v)=>setState(()=>role=v??'student')),
     for(final k in ['memberCode','faculty',if(role=='student')...['major','classCode','cohort','trainingMode'] else 'employmentType'])
       TextField(controller:fields[k],decoration:InputDecoration(labelText:_label(k))),
     if(role=='lecturer')...[
       DropdownButtonFormField<String>(value:['','Cử nhân','Kỹ sư','Thạc sĩ','Tiến sĩ'].contains(degree)?degree:'',decoration:InputDecoration(labelText:_label('degree')),
         items:['','Cử nhân','Kỹ sư','Thạc sĩ','Tiến sĩ'].map((v)=>DropdownMenuItem(value:v,child:Text(v.isEmpty?'—':v))).toList(),onChanged:(v)=>setState(()=>degree=v??'')),
       DropdownButtonFormField<String>(value:['','Phó Giáo sư','Giáo sư'].contains(rank)?rank:'',decoration:InputDecoration(labelText:_label('academicRank')),
         items:['','Phó Giáo sư','Giáo sư'].map((v)=>DropdownMenuItem(value:v,child:Text(v.isEmpty?'—':v))).toList(),onChanged:(v)=>setState(()=>rank=v??'')),
     ],
   ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text('cancel'.tr)),FilledButton(onPressed:(){
     if(fields['schoolName']!.text.trim().isEmpty)return;
     Navigator.pop(context,{'schoolId':schoolId,'schoolName':fields['schoolName']!.text.trim(),'role':role,
       for(final k in ['memberCode','faculty',if(role=='student')...['major','classCode','cohort','trainingMode'] else 'employmentType'])k:fields[k]!.text.trim(),
       if(role=='lecturer')...{'degree':degree,'academicRank':rank}});
   },child:Text(profileText('Xong','Done')))]);
}
