import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';

String profileText(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
bool schoolSsoSupported(SchoolInfo s)=>RegExp(r'^oidc\.[A-Za-z0-9_-]{1,80}$').hasMatch(s.authProviderId);
bool demoSchoolSupported(SchoolInfo s)=>RestApiConfig.localDemo&&s.id=='demo-k46-school'&&s.authMode=='demo_school';

/// Schools own real credentials. Only the isolated demo resolves numeric
/// identifiers to synthetic Auth aliases; no production credential forwarding.
class SchoolAccountSignIn extends StatefulWidget {
  const SchoolAccountSignIn({super.key});
  @override State<SchoolAccountSignIn> createState()=>_SchoolAccountSignInState();
}
class _SchoolAccountSignInState extends State<SchoolAccountSignIn>{
  final _identifier=TextEditingController(),_password=TextEditingController();
  late final Future<List<SchoolInfo>> _schools=OrgService.watchSchools().first.timeout(const Duration(seconds:12));
  String _school='',_message='';bool _busy=false;
  @override void dispose(){_identifier.dispose();_password.dispose();super.dispose();}
  Future<void> _signIn(SchoolInfo school)async{
    if(_busy)return;
    setState((){_busy=true;_message='';});
    var completed=false,authenticated=false;
    try{
      final auth=FirebaseAuth.instance;
      UserCredential result;
      if(demoSchoolSupported(school)){
        final client=QrApiClient(baseUrl:RestApiConfig.baseUrl,tokenProvider:(_)async=>null);
        String alias;
        try{alias=await client.resolveDemoIdentifier(school.id,_identifier.text.trim());}finally{client.close();}
        result=await auth.signInWithEmailAndPassword(email:alias,password:_password.text);
      }else if(!RestApiConfig.localDemo&&schoolSsoSupported(school)){
        final provider=OAuthProvider(school.authProviderId);
        result=kIsWeb?await auth.signInWithPopup(provider):await auth.signInWithProvider(provider);
      }else{throw StateError('School login unavailable');}
      authenticated=true;
      final uid=result.user?.uid;
      if(uid==null)throw StateError('No account');
      final box=GetStorage();await box.remove('role');await box.remove('schoolId');
      if(Get.isRegistered<UserSessionController>())Get.find<UserSessionController>().clearSession();
      if(!demoSchoolSupported(school)&&result.user?.emailVerified==true){
        final client=attendanceClient(uid);
        try{await client.linkSchoolIdentity(school.id);}catch(_){
          // Existing verified membership/claim remains available. Never merge
          // an already bound school identity silently.
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(profileText(
            'Chưa liên kết được hồ sơ trường. Kiểm tra trong trang cá nhân.','School profile not yet linked. Check your profile.'))));
        }finally{client.close();}
      }
      if(!mounted||auth.currentUser?.uid!=uid)return;
      completed=true;Get.offAllNamed('/AccountWorkspace', arguments: WorkspaceEntryIntent.school(school.id));
    }catch(_){
      if(mounted)setState(()=>_message=profileText('Không đăng nhập được. Kiểm tra tài khoản hoặc đăng nhập tài khoản cá nhân cũ để liên kết trường.','Unable to sign in. Check credentials or sign in to your existing personal account to link the school.'));
    }finally{
      _password.clear();
      if(authenticated&&!completed)await FirebaseAuth.instance.signOut();
      if(mounted)setState(()=>_busy=false);
    }
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(profileText('Đăng nhập tài khoản trường','School sign-in'))),
    body:FutureBuilder<List<SchoolInfo>>(future:_schools,builder:(context,snapshot){
      if(snapshot.hasError)return Center(child:Text(profileText('Không tải được danh sách trường','School catalogue unavailable')));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final schools=snapshot.data!;
      SchoolInfo? selected;for(final s in schools){if(s.id==_school)selected=s;}
      final demo=selected!=null&&demoSchoolSupported(selected);
      final supported=selected!=null&&(demo||(!RestApiConfig.localDemo&&schoolSsoSupported(selected)));
      return ListView(padding:const EdgeInsets.all(20),children:[
        AuthSchoolField(schools:schools,selectedId:_school,onChanged:(id){if(!_busy)setState(()=>_school=id??'');}),
        const SizedBox(height:16),
        if(demo)...[
          TextField(controller:_identifier,enabled:!_busy,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:profileText('Mã sinh viên / giảng viên','Student / lecturer ID'))),
          TextField(controller:_password,enabled:!_busy,obscureText:true,decoration:InputDecoration(labelText:profileText('Mật khẩu','Password'))),
        ]else if(selected!=null)
          Text(supported?profileText('Bạn sẽ được chuyển sang trang xác thực của trường.','Continue to the school identity provider.'):
            profileText('Trường chưa hỗ trợ đăng nhập tích hợp. Hãy đăng nhập bằng tài khoản cá nhân.','School sign-in is not configured. Use a personal account.')),
        const SizedBox(height:16),
        FilledButton(onPressed:_busy||!supported?null:()=>_signIn(selected!),child:Text(_busy?profileText('Đang xác thực…','Signing in…'):profileText('Đăng nhập','Sign in'))),
        if(_message.isNotEmpty)Text(_message,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]);
    }));
}
