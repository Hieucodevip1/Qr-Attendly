import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/views/shared/PasswordUpdateDialog.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart' show AuthInlineFeedback;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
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
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';
import 'package:qr_attendly/views/shared/RecoverPasswordPage.dart';

Map<String,dynamic> _map(dynamic v)=>v is Map?Map<String,dynamic>.from(v):{};
List<Map<String,dynamic>> _maps(dynamic v)=>v is List?v.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList():[];
String _label(String key)=>({
 'displayName':profileText('Họ và tên','Full name'),'memberCode':profileText('Mã sinh viên / giảng viên','Member ID'),
 'contactEmail':profileText('Email cá nhân','Personal email'),
 'contactPhone':profileText('Số điện thoại','Phone number'),
 'faculty':profileText('Khoa / bộ môn','Faculty / department'),'major':profileText('Ngành','Major'),
 'classCode':profileText('Lớp','Class'),'cohort':profileText('Khóa','Cohort'),'trainingMode':profileText('Hình thức đào tạo','Training mode'),
 'degree':profileText('Học vị','Degree'),'academicRank':profileText('Học hàm','Academic rank'),
 'employmentType':profileText('Hình thức công tác','Employment type'),
})[key]??key;

enum UserProfileMode { combined, profile, security, password, recovery, affiliations }

class UserProfilePage extends StatefulWidget{
 final String uid;
 final UserProfileMode mode;
 final String? schoolId,role;
 final Widget? bottomNavigationBar;
 final ValueChanged<String>? onDisplayNameChanged;
 const UserProfilePage({super.key,required this.uid,this.mode=UserProfileMode.combined,this.schoolId,this.role,this.bottomNavigationBar,this.onDisplayNameChanged});
 @override State<UserProfilePage> createState()=>_UserProfilePageState();
}
class _UserProfilePageState extends State<UserProfilePage>{
 Map<String,dynamic>? _data;bool _busy=false,_messageSuccess=false,_passwordOpened=false;String _error='';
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
   if(mounted&&widget.mode==UserProfileMode.password&&_data!=null&&!_passwordOpened){
     _passwordOpened=true;
     WidgetsBinding.instance.addPostFrameCallback((_)async{
       if(!mounted||ModalRoute.of(context)?.isCurrent!=true)return;
       await _password();
       if(mounted&&ModalRoute.of(context)?.isCurrent==true&&_error.isEmpty)Navigator.of(context).pop();
     });
   }
 }
 Future<bool> _save()async{
   if(_busy)return false;
   setState((){_busy=true;_messageSuccess=false;_error='';});
   QrApiClient? client;
   try{
     client=attendanceClient(widget.uid);
     final result=await client.profile(changes:{'displayName':_name.text.trim(),'contactEmail':_email.text.trim(),'contactPhone':_phone.text.trim(),
       'affiliations':_affiliations,'onboardingComplete':true});
     requireAttendanceAccount(widget.uid);
     if(mounted){setState((){_data=result;_messageSuccess=true;_error=profileText('Đã lưu hồ sơ.','Profile saved.');});widget.onDisplayNameChanged?.call(_name.text.trim());}
     return true;
   }catch(_){_message(profileText('Không lưu được. Kiểm tra thông tin.','Unable to save. Check the fields.'));return false;}
   finally{client?.close();if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _editContact()async{
   if(_busy)return;
   final edited=await showModalBottomSheet<Map<String,String>>(context:context,
     isScrollControlled:true,showDragHandle:true,useSafeArea:true,
     builder:(_)=>_ContactSheet(initial:{
       'displayName':_name.text,'contactPhone':_phone.text,'contactEmail':_email.text,
     }));
   if(!mounted||edited==null)return;
   final previous=[_name.text,_email.text,_phone.text];
   setState((){
     _name.text=edited['displayName']??'';
     _email.text=edited['contactEmail']??'';
     _phone.text=edited['contactPhone']??'';
   });
   final saved=await _save();
   if(mounted&&!saved)setState((){_name.text=previous[0];_email.text=previous[1];_phone.text=previous[2];});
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
   final changed=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>PasswordUpdateDialog(
       title:profileText('Đổi mật khẩu','Change password'),action:profileText('Lưu thay đổi','Save changes'),needsCurrent:true,fullPage:true,bottomNavigationBar:widget.bottomNavigationBar,
       submit:(old,next)async{
         requireAttendanceAccount(widget.uid);
         final result=await current.reauthenticateWithCredential(
           EmailAuthProvider.credential(email:current.email!,password:old!));
         requireAttendanceAccount(widget.uid);
         if(result.user?.uid!=widget.uid)throw StateError('Account changed');
         await current.updatePassword(next);
         requireAttendanceAccount(widget.uid);
       },
     )));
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
 String _value(Object? value){
   final text=(value??'').toString().trim();
   return text.isEmpty?profileText('Chưa cung cấp','Not provided'):text;
 }
 String _personalLabel(String key)=>key=='displayName'?profileText('Tên hiển thị','Display name'):_label(key);
 Future<void> _password()async{
   final data=_data;
   if(data==null||_busy)return;
   if(data['initialPasswordPending']==true&&RestApiConfig.localDemo){
     await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>InitialDemoPasswordPage(uid:widget.uid,
       minimumLength:demoInitialPasswordMinimum(data['initialPasswordMinLength'],localDemo:RestApiConfig.localDemo),
       canDefer:data['canDeferPassword']==true,bottomNavigationBar:widget.bottomNavigationBar)));
   }else{await _changePassword();}
 }
 void _recover(){
   Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const RecoverPasswordPage()));
 }
 void _openMode(UserProfileMode mode)=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>UserProfilePage(
   uid:widget.uid,mode:mode,schoolId:widget.schoolId,role:widget.role,bottomNavigationBar:widget.bottomNavigationBar)));
 Widget _rows(Map<String,String> values)=>V2Panel(child:Column(children:[
   for(final entry in values.entries)...[
     V2InformationRow(label:entry.key,value:entry.value),
     if(entry.key!=values.keys.last)const Divider(height:1),
   ],
 ]));
 List<Widget> _official(Map<String,dynamic> data){
   final rows=_maps(data['official']).where((r)=>
     (widget.schoolId==null||r['schoolId']==widget.schoolId)&&(widget.role==null||r['role']==widget.role)).toList();
   return [
     V2HomeSectionTitle(title:profileText('Thông tin từ trường','School information')),
     const SizedBox(height:10),
     if(rows.isEmpty)V2DataState(icon:Icons.school_outlined,title:profileText('Chưa có hồ sơ do trường xác thực.','No verified school profile yet.')),
     for(final row in rows)...[
       if(rows.length>1)Text(_value(row['schoolName'])),
       _rows({
         profileText('Họ và tên','Full name'):_value(_map(row['profile'])['displayName']),
         profileText('Mã sinh viên / giảng viên','Member ID'):_value(_map(row['profile'])['memberCode']),
         profileText('Lớp sinh hoạt','Class'):_value(_map(row['profile'])['classCode']),
         profileText('Nhóm lịch chuyên ngành','Schedule group'):_value(_map(row['profile'])['groupCode']),
         profileText('Khoa','Faculty'):_value(_map(row['profile'])['faculty']),
         profileText('Khóa học','Cohort'):_value(_map(row['profile'])['cohort']),
         profileText('Email trường','School email'):_value(_map(row['profile'])['schoolEmail']??_map(row['profile'])['email']),
         for(final f in _map(row['profile']).entries)
           if(!const ['displayName','memberCode','classCode','groupCode','faculty','cohort','schoolEmail','email'].contains(f.key))_label(f.key):_value(f.value),
       }),
       const SizedBox(height:10),
     ],
   ];
 }
 @override Widget build(BuildContext context){
   final data=_data,identity=_map(data?['identity']),recovery=_map(data?['recovery']);
   final p=V2Design.of(context), mode=widget.mode;
   final name=_name.text.trim().isEmpty?_value(identity['displayName']):_name.text.trim();
   final title=switch(mode){
     UserProfileMode.security=>profileText('Tài khoản và bảo mật','Account and security'),
     UserProfileMode.password=>profileText('Đổi mật khẩu','Change password'),
     UserProfileMode.recovery=>profileText('Phương thức khôi phục','Recovery methods'),
     UserProfileMode.affiliations=>profileText('Trường tự khai','Self-reported affiliations'),
     _=>profileText('Thông tin cá nhân','Personal profile'),
   };
   return Scaffold(appBar:AppBar(title:Text(title)),bottomNavigationBar:_busy?null:widget.bottomNavigationBar,
     body:data==null&&_busy?const Center(child:CircularProgressIndicator()):WorkspaceDetailList(maxWidth:620,children:[
       if(data==null)V2DataState(icon:Icons.cloud_off_outlined,title:_error,error:true,
         actionLabel:profileText('Thử lại','Retry'),onAction:_busy?null:_load)
       else if(data['mustChangePassword']==true)...[
         V2Notice(message:profileText('Cần đổi mật khẩu ban đầu trước khi tiếp tục.','Change the initial password before continuing.')),
         FilledButton(onPressed:_busy?null:_password,child:Text(title)),
       ]else...[
         if(mode==UserProfileMode.profile||mode==UserProfileMode.combined)...[
           const SizedBox(height:16),
           Center(child:CircleAvatar(radius:33,backgroundColor:p.accentSoft,child:Text(homeInitials(name),
             style:TextStyle(color:p.accent,fontSize:24,fontWeight:FontWeight.w900)))),
           const SizedBox(height:12),
           Text(name,textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontSize:22,fontWeight:FontWeight.w800)),
           if(widget.role!=null)Text(widget.role!.tr,textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
           const SizedBox(height:30),
           ..._official(data),
           const SizedBox(height:14),
           V2HomeSectionTitle(title:profileText('Thông tin bổ sung','Additional information')),
           const SizedBox(height:10),
           _rows({for(final f in {'displayName':_name,'contactPhone':_phone,'contactEmail':_email}.entries)
             _personalLabel(f.key):_value(f.value.text)}),
           const SizedBox(height:12),
           OutlinedButton.icon(key:const Key('profile-edit-contact'),onPressed:_busy?null:_editContact,
             icon:const Icon(Icons.edit_outlined),label:Text(profileText('Chỉnh sửa thông tin bổ sung','Edit additional information'))),
           if(mode==UserProfileMode.combined)TextButton(onPressed:()=>_openMode(UserProfileMode.affiliations),
             child:Text(profileText('Trường tự khai','Self-reported affiliations'))),
         ],
         if(mode==UserProfileMode.affiliations)...[
           V2Notice(message:profileText('Thông tin tự khai không cấp quyền sử dụng dữ liệu trường.','Self-reported information does not grant access to school data.')),
           for(var i=0;i<_affiliations.length;i++)ListTile(title:Text(_affiliations[i]['schoolName'].toString()),
             subtitle:Text(profileText('Chưa xác thực','Unverified')),onTap:_busy?null:()=>_affiliation(i),
             trailing:IconButton(onPressed:_busy?null:()=>setState(()=>_affiliations.removeAt(i)),icon:const Icon(Icons.delete_outline))),
           OutlinedButton.icon(onPressed:_busy||_affiliations.length>=10?null:()=>_affiliation(),icon:const Icon(Icons.add),label:Text(profileText('Thêm trường / hồ sơ tự khai','Add affiliation'))),
           FilledButton.icon(onPressed:_busy?null:_save,icon:const Icon(Icons.save_outlined),label:Text(profileText('Lưu thông tin','Save profile'))),
           if(!StagingConfig.enabled&&!RestApiConfig.localDemo)OutlinedButton.icon(onPressed:_busy?null:_linkSchool,icon:const Icon(Icons.link),label:Text(profileText('Liên kết tài khoản trường','Link school account'))),
         ],
         if(mode==UserProfileMode.security||mode==UserProfileMode.combined)...[
           WorkspaceMenuGroup(title:profileText('Bảo mật','Security'),children:[
             WorkspaceMenuRow(icon:Icons.lock_outline,title:profileText('Đổi mật khẩu','Change password'),
               subtitle:profileText('Đổi thông tin đăng nhập','Change sign-in credentials'),onTap:_busy?null:_password),
             WorkspaceMenuRow(icon:Icons.mail_outline,title:profileText('Phương thức khôi phục','Recovery methods'),
               subtitle:profileText('Email hoặc số điện thoại xác minh','Verified email or phone'),onTap:()=>_openMode(UserProfileMode.recovery)),
             WorkspaceMenuRow(icon:Icons.shield_outlined,title:profileText('Phiên đăng nhập','Sign-in session'),
               subtitle:profileText('Thông tin thiết bị hiện tại','Current device information'),onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
                 title:Text(profileText('Phiên đăng nhập','Sign-in session')),content:Text(profileText('Bạn đang đăng nhập trên thiết bị này. Chưa có danh sách phiên từ máy chủ.','You are signed in on this device. Server session listing is unavailable.')),
                 actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('ok'.tr))]))),
           ]),
           const SizedBox(height:12),
           V2Notice(title:profileText('Bảo vệ tài khoản','Account protection'),message:profileText('Mật khẩu mặc định chỉ dùng trong dữ liệu kiểm thử.','Initial demo passwords are only for test data.')),
           const SizedBox(height:16),
           V2HomeSectionTitle(title:profileText('Khóa ứng dụng','App lock')),
           const SizedBox(height:10),
           V2Panel(child:Column(children:[
             SwitchListTile(contentPadding:EdgeInsets.zero,value:false,onChanged:null,title:Text(profileText('Mã khóa ứng dụng','App PIN')),
               subtitle:Text(profileText('Chưa hỗ trợ khóa cục bộ','Local app lock unavailable'))),
             const Divider(height:1),
             SwitchListTile(contentPadding:EdgeInsets.zero,value:false,onChanged:null,title:Text(profileText('Vân tay / Face ID','Fingerprint / Face ID')),
               subtitle:Text(profileText('Cần khóa ứng dụng và thiết bị hỗ trợ','Requires app lock and a supported device'))),
           ])),
           const SizedBox(height:12),
           V2Notice(title:profileText('Bảo mật thiết bị','Device security'),message:profileText('Chưa tích hợp PIN hoặc sinh trắc học. Không thu thập dữ liệu này.','PIN and biometrics are not integrated. No such data is collected.')),
         ],
         if(mode==UserProfileMode.password)...[
           V2Notice(title:profileText('Xác minh bảo mật','Security verification'),message:profileText('Bạn cần xác minh tài khoản trước khi đổi mật khẩu.','Verify your account before changing the password.')),
           FilledButton.icon(onPressed:_busy?null:_password,icon:const Icon(Icons.lock_outline),label:Text(profileText('Đổi mật khẩu','Change password'))),
           OutlinedButton(onPressed:_recover,child:Text(profileText('Quên mật khẩu?','Forgot password?'))),
         ],
         if(mode==UserProfileMode.recovery||mode==UserProfileMode.combined)...[
           _rows({
             profileText('Email đăng nhập','Sign-in email'):_value(identity['email']),
             profileText('Xác thực email','Email verification'):recovery['emailVerified']==true?profileText('Đã xác thực','Verified'):profileText('Chưa xác thực','Not verified'),
             profileText('Điện thoại khôi phục','Recovery phone'):recovery['phoneVerified']==true?profileText('Đã xác thực','Verified'):profileText('Chưa xác thực','Not verified'),
           }),
           const SizedBox(height:12),
           OutlinedButton(onPressed:_recover,child:Text(profileText('Quên mật khẩu','Forgot password'))),
           if(!StagingConfig.enabled&&!RestApiConfig.localDemo&&recovery['googleLinked']!=true)OutlinedButton(onPressed:_busy?null:_linkGoogle,child:Text(profileText('Liên kết Gmail / Google','Link Google account'))),
           if(!StagingConfig.enabled&&!RestApiConfig.localDemo&&recovery['googleLinked']==true&&recovery['passwordProvider']==true)OutlinedButton(onPressed:_busy?null:_resetWithGoogle,child:Text(profileText('Đặt lại mật khẩu bằng Google','Reset password using Google'))),
           if(!StagingConfig.enabled&&recovery['phoneVerified']!=true&&recovery['passwordProvider']==true)OutlinedButton(onPressed:_busy?null:_linkPhone,child:Text(profileText('Xác minh điện thoại','Verify recovery phone'))),
           if(data['initialPasswordPending']==true&&RestApiConfig.localDemo&&data['canDeferPassword']==true)SwitchListTile(
             value:GetStorage().read(passwordReminderKey(widget.uid))!=false,title:Text('authOptionalReminder'.tr),
             subtitle:Text('authReminderLimit'.tr),onChanged:_busy?null:(value)async{
               if(FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
               try{await GetStorage().write(passwordReminderKey(widget.uid),value);if(mounted)setState((){});}
               catch(_){_message('workspaceActionFailed'.tr);}
             }),
         ],
       ],
       if(_error.isNotEmpty)AuthInlineFeedback(message:_error,success:_messageSuccess,onDismiss:()=>setState(()=>_error='')),
       if(_busy)const LinearProgressIndicator(),
     ]));
 }

}

/// Editing uses a separate draft; closing the sheet never mutates saved or
/// official profile data. Existing save endpoint still enforces account scope.
class _ContactSheet extends StatefulWidget{
  final Map<String,String> initial;
  const _ContactSheet({required this.initial});
  @override State<_ContactSheet> createState()=>_ContactSheetState();
}
class _ContactSheetState extends State<_ContactSheet>{
  late final fields={for(final entry in widget.initial.entries)
    entry.key:TextEditingController(text:entry.value)};
  @override void dispose(){for(final field in fields.values)field.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return SafeArea(top:false,child:SingleChildScrollView(
      padding:EdgeInsets.fromLTRB(20,4,20,24+MediaQuery.viewInsetsOf(context).bottom),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        V2Heading(title:profileText('Chỉnh sửa thông tin','Edit information'),
          trailing:IconButton(tooltip:MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))),
        Text(profileText('Thông tin do trường cấp vẫn ở chế độ chỉ đọc.','School-provided information remains read-only.'),style:TextStyle(color:p.muted)),
        const SizedBox(height:16),
        for(final entry in fields.entries)...[
          Text(entry.key=='displayName'?profileText('Tên hiển thị','Display name'):_label(entry.key),style:TextStyle(color:p.ink,fontSize:12,fontWeight:FontWeight.w700)),
          const SizedBox(height:7),
          TextField(controller:entry.value,keyboardType:entry.key=='contactEmail'?TextInputType.emailAddress:
            entry.key=='contactPhone'?TextInputType.phone:TextInputType.name,
            decoration:const InputDecoration()),
          const SizedBox(height:13),
        ],
        FilledButton.icon(onPressed:()=>Navigator.pop(context,{for(final entry in fields.entries)entry.key:entry.value.text.trim()}),
          icon:const Icon(Icons.check),label:Text(profileText('Lưu','Save'))),
      ]),
    ));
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
