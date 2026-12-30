import 'dart:async';

import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/services/GoogleAccountService.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthSignupForm.dart';
import 'package:qr_attendly/views/shared/PhoneAccountRecovery.dart';

String profileText(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
bool schoolSsoSupported(SchoolInfo s)=>RegExp(r'^oidc\.[A-Za-z0-9_-]{1,80}$').hasMatch(s.authProviderId);
bool demoSchoolSupported(SchoolInfo s)=>RestApiConfig.localDemo&&s.id=='demo-k46-school'&&s.authMode=='demo_school';

/// Schools own real credentials. Only the isolated demo resolves numeric
/// identifiers to synthetic Auth aliases; no production credential forwarding.
class SchoolAccountSignIn extends StatefulWidget {
  final Future<List<SchoolInfo>> Function()? loadSchools;
  const SchoolAccountSignIn({super.key, this.loadSchools});
  @override State<SchoolAccountSignIn> createState()=>_SchoolAccountSignInState();
}
class _SchoolAccountSignInState extends State<SchoolAccountSignIn>{
  final _form = GlobalKey<FormState>();
  final _identifier=TextEditingController(),_password=TextEditingController();
  late Future<List<SchoolInfo>> _schools = _loadSchools();
  String _school='';
  String? _messageKey;
  bool _busy=false, _success=false;

  Future<List<SchoolInfo>> _loadSchools() async {
    final schools=await (widget.loadSchools != null ? widget.loadSchools!() : OrgService.fetchSchools());
    // Preselect only the real, sole configured K46 demo school. Never invent
    // catalogue entries or silently choose a real production school.
    if(mounted&&_school.isEmpty&&schools.length==1&&demoSchoolSupported(schools.single)){
      _school=schools.single.id;
    }
    return schools;
  }

  void _refreshSchools() {
    if (_busy) return;
    setState(() {
      _school = '';
      _identifier.clear();
      _password.clear();
      _messageKey = null;
      _schools = _loadSchools();
    });
  }

  Widget _catalogueFeedback(String message) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('schoolLabel'.tr,style:TextStyle(color:AuthPalette.of(context).ink,fontWeight:FontWeight.w700)),
    const SizedBox(height:8),
    AuthInlineFeedback(message: message),
    if(RestApiConfig.localDemo)Padding(padding:const EdgeInsets.only(top:10),
      child:Text(profileText('Bản thử nghiệm cần giữ kết nối với Firebase Emulator trên máy tính.',
        'The test build needs a connection to Firebase Emulator on your computer.'),
        style:TextStyle(color:AuthPalette.of(context).muted,fontSize:13))),
    const SizedBox(height: 12),
    OutlinedButton.icon(
      key: const ValueKey('refresh-school-catalogue'),
      onPressed: _refreshSchools,
      icon: const Icon(Icons.refresh),
      label: Text('authSchoolCatalogueRetry'.tr),
    ),
  ]);

  @override void dispose(){_identifier.dispose();_password.dispose();super.dispose();}

  void _clearFeedback() {
    if (mounted && _messageKey != null) setState(() => _messageKey = null);
  }
  void _feedback(String key, {bool success = false}) {
    if (mounted) setState(() { _messageKey = key; _success = success; });
  }

  Future<void> _signIn(SchoolInfo school)async{
    if(_busy||_form.currentState?.validate()!=true)return;
    setState((){_busy=true;_messageKey=null;});
    final identifier=_identifier.text.trim(), password=_password.text;
    var completed=false;
    String? authenticatedUid;
    final auth=FirebaseAuth.instance;
    try{
      UserCredential result;
      if(demoSchoolSupported(school)){
        final client=QrApiClient(baseUrl:RestApiConfig.baseUrl,tokenProvider:(_)async=>null);
        String alias;
        try{alias=await client.resolveDemoIdentifier(school.id,identifier);}finally{client.close();}
        result=await auth.signInWithEmailAndPassword(email:alias,password:password);
      }else if(!RestApiConfig.localDemo&&schoolSsoSupported(school)){
        final provider=OAuthProvider(school.authProviderId);
        result=kIsWeb?await auth.signInWithPopup(provider):await auth.signInWithProvider(provider);
      }else{throw StateError('School login unavailable');}
      authenticatedUid=result.user?.uid;
      if(authenticatedUid==null||auth.currentUser?.uid!=authenticatedUid)throw StateError('No account');
      final uid = authenticatedUid;
      final box=GetStorage();await box.remove('role');await box.remove('schoolId');
      if(Get.isRegistered<UserSessionController>())Get.find<UserSessionController>().clearSession();
      if(!demoSchoolSupported(school)&&result.user?.emailVerified==true){
        final client=attendanceClient(uid);
        try{await client.linkSchoolIdentity(school.id);}catch(_){
          // No automatic merging of separate accounts; workspace still
          // verifies grants and explains an unavailable selected school.
        }finally{client.close();}
      }
      if(!mounted||auth.currentUser?.uid!=uid)return;
      completed=true;Get.offAllNamed('/AccountWorkspace', arguments: WorkspaceEntryIntent.school(school.id));
    }on FirebaseAuthException catch(error){
      if(!GoogleAccountService.cancelled(error.code)) {
        _feedback(authFailureMessageKey(error.code,localDemo:RestApiConfig.localDemo));
      }
    }on TimeoutException catch(_){
      _feedback(RestApiConfig.localDemo?'authLocalConnectionFailed':'authConnectionFailed');
    }on http.ClientException catch(_){
      _feedback(RestApiConfig.localDemo?'authLocalConnectionFailed':'authConnectionFailed');
    }on QrApiException catch(error){
      _feedback((error.status??0)>=500?'authLocalConnectionFailed':'authSchoolLoginFailed');
    }catch(_){
      _feedback('authSchoolLoginFailed');
    }finally{
      if(!completed && authenticatedUid!=null && auth.currentUser?.uid==authenticatedUid){
        try{await auth.signOut();}catch(_){}
      }
      if(mounted){_password.clear();setState(()=>_busy=false);}
    }
  }

  Future<void> _recover() async {
    if (_busy) return;
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('authPasswordRecoveryTitle'.tr),
      content: Text('authSchoolRecoveryHint'.tr),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr)),
        if (RestApiConfig.localDemo) FilledButton(onPressed: () => Navigator.pop(ctx, true),
          child: Text('authPasswordResetPhone'.tr)),
      ],
    ));
    if (!mounted || accepted != true || !RestApiConfig.localDemo) return;
    final recovered = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => const PhoneAccountRecovery()));
    if (mounted && recovered == true) _feedback('authResetSuccess', success: true);
  }

  @override Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:AuthEntryShell(
    backEnabled:!_busy,title:profileText('Đăng nhập tài khoản trường','School sign-in'),
    subtitle:profileText('Đăng nhập bằng tài khoản do nhà trường cấp.','Sign in with the account provided by your school.'),
    child:FutureBuilder<List<SchoolInfo>>(future:_schools,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('schoolLabel'.tr),
        const SizedBox(height:14),
        const LinearProgressIndicator(),
        const SizedBox(height:12),
        Text(profileText('Đang tải danh sách trường…','Loading schools…')),
      ]);
      if(snapshot.hasError||!snapshot.hasData)
        return _catalogueFeedback('authSchoolCatalogueUnavailable'.tr);
      final schools=snapshot.data!;
      if(schools.isEmpty) return _catalogueFeedback('authSchoolCatalogueEmpty'.tr);
      SchoolInfo? selected;for(final s in schools){if(s.id==_school)selected=s;}
      final demo=selected!=null&&demoSchoolSupported(selected);
      final supported=selected!=null&&(demo||(!RestApiConfig.localDemo&&schoolSsoSupported(selected)));
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Form(key:_form,child:AutofillGroup(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          AuthSchoolField(schools:schools,selectedId:_school,enabled:!_busy,onChanged:(id){
            if(!_busy)setState((){_school=id??'';_identifier.clear();_password.clear();_messageKey=null;});
          }),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            key: const ValueKey('refresh-school-catalogue'),
            onPressed: _busy ? null : _refreshSchools,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text('authSchoolCatalogueRetry'.tr),
          )),
          const SizedBox(height:12),
          if(demo)...[
            AuthTextField(controller:_identifier,enabled:!_busy,label:profileText('Tên đăng nhập','Username'),
              hint:'authSchoolUsernameHint'.tr,icon:Icons.badge_outlined,
              keyboard:TextInputType.number,autofill:const [AutofillHints.username],
              onChanged:(_)=>_clearFeedback(),
              validate:(v)=>RegExp(r'^\d{10}$').hasMatch(v.trim())?null:'authSchoolUsernameInvalid'.tr),
            const SizedBox(height:16),
            AuthPasswordField(controller:_password,enabled:!_busy,label:'password'.tr,
              hint:profileText('Nhập mật khẩu','Enter password'),
              onChanged:(_)=>_clearFeedback()),
          ]else if(selected!=null)
            Text(supported?profileText('Bạn sẽ được chuyển sang trang xác thực của trường.','Continue to the school identity provider.'):
              'authSchoolNotSupported'.tr),
          if(_messageKey!=null)...[
            const SizedBox(height:12),
            AuthInlineFeedback(message:_messageKey!.tr,success:_success,onDismiss:_clearFeedback),
          ],
          if(selected!=null)Align(alignment:Alignment.centerRight,
            child:TextButton(onPressed:_busy?null:_recover,child:Text('forgotPassword'.tr))),
          const SizedBox(height:16),
          FilledButton(onPressed:_busy||!supported?null:()=>_signIn(selected!),
            child:_busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):Text('signIn'.tr)),
        ]))),
        const SizedBox(height:12),
        Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text(profileText('Không thuộc trường?','Not part of a school?'),style:TextStyle(color:AuthPalette.of(context).muted,fontSize:12)),
          TextButton(onPressed:_busy?null:()=>Get.toNamed('/AccountSignIn'),
            child:Text(profileText('Tài khoản cá nhân','Personal account'))),
        ]),
      ]);
    })));
}
