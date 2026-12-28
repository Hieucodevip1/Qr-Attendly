import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

class InitialDemoPasswordPage extends StatefulWidget{
 final String uid;
 const InitialDemoPasswordPage({super.key,required this.uid});
 @override State<InitialDemoPasswordPage> createState()=>_InitialDemoPasswordPageState();
}
class _InitialDemoPasswordPageState extends State<InitialDemoPasswordPage>{
 final _password=TextEditingController(),_confirm=TextEditingController(),_current=TextEditingController();
 bool _busy=false,_needsReauth=false;String _message='';
 @override void dispose(){_password.dispose();_confirm.dispose();_current.dispose();super.dispose();}
 Future<void> _change()async{
   if(_busy)return;
   if(_password.text.length<12||!RegExp(r'[A-Za-z]').hasMatch(_password.text)||
     !RegExp(r'[0-9]').hasMatch(_password.text)||_password.text!=_confirm.text){
     setState(()=>_message=profileText('Mật khẩu phải có ít nhất 12 ký tự, chứa chữ và số, hai lần nhập giống nhau.','Use at least 12 characters with letters and digits; confirm the password.'));return;
   }
   setState(()=>_busy=true);final client=attendanceClient(widget.uid);
   try{
     if(_needsReauth){
       requireAttendanceAccount(widget.uid);
       final user=FirebaseAuth.instance.currentUser!;
       if(user.email==null||_current.text.isEmpty)throw StateError('Reauthentication required');
       await user.reauthenticateWithCredential(EmailAuthProvider.credential(email:user.email!,password:_current.text));
       requireAttendanceAccount(widget.uid);
       await user.getIdToken(true);
     }
     final result=await client.changeInitialDemoPassword(_password.text);
     if(result['changed']!=true)throw StateError('Change failed');
     requireAttendanceAccount(widget.uid);
     await FirebaseAuth.instance.signOut();final box=GetStorage();await box.remove('role');await box.remove('schoolId');
     if(mounted)Get.offAllNamed('/AccountSignIn');
   }on QrApiException catch(e){
     if(mounted)setState(()=>_message=e.code=='RECENT_LOGIN_REQUIRED'?profileText('Vui lòng đăng xuất và đăng nhập lại trước khi đổi mật khẩu.','Sign out and sign in again before changing the password.'):
       profileText('Không đổi được mật khẩu. Chọn mật khẩu khác mật khẩu ban đầu.','Choose a password different from the initial password.'));
   }catch(_){if(mounted)setState(()=>_message=profileText('Đổi mật khẩu không thành công.','Password change failed.'));}
   finally{client.close();_password.clear();_confirm.clear();_current.clear();if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
   appBar:AppBar(title:Text(profileText('Đổi mật khẩu lần đầu','Initial password change'))),
   body:ListView(padding:const EdgeInsets.all(20),children:[
     Text(profileText('Mật khẩu mặc định chỉ dùng để kích hoạt demo. Sau khi đổi, đăng nhập lại bằng mật khẩu mới.','The initial password is for demo activation only. Sign in again with your new password.')),
     if(_needsReauth)TextField(controller:_current,enabled:!_busy,obscureText:true,decoration:InputDecoration(labelText:profileText('Mật khẩu hiện tại','Current password'))),
     TextField(controller:_password,enabled:!_busy,obscureText:true,decoration:InputDecoration(labelText:profileText('Mật khẩu mới','New password'))),
     TextField(controller:_confirm,enabled:!_busy,obscureText:true,decoration:InputDecoration(labelText:profileText('Nhập lại mật khẩu','Confirm password'))),
     FilledButton(onPressed:_busy?null:_change,child:Text(profileText('Đổi mật khẩu','Change password'))),
     if(_message.isNotEmpty)Text(_message),if(_busy)const LinearProgressIndicator(),
   ])));
}
