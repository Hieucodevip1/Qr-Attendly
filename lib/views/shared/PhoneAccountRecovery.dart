import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

/// An entered phone number is never a recovery grant. Only an SMS credential
/// verified by Firebase and linked to the same UID can restore that account.
class PhoneAccountRecovery extends StatefulWidget{
  final String? linkUid;
  const PhoneAccountRecovery({super.key,this.linkUid});
  @override State<PhoneAccountRecovery> createState()=>_PhoneAccountRecoveryState();
}
class _PhoneAccountRecoveryState extends State<PhoneAccountRecovery>{
  final _phone=TextEditingController(),_code=TextEditingController(),_password=TextEditingController();
  ConfirmationResult? _confirmation;String? _verificationId,_recoveredUid;
  bool _busy=false,_sent=false,_verifying=false;String _message='';
  FirebaseAuth get _auth=>FirebaseAuth.instance;
  bool get _link=>widget.linkUid!=null;
  @override void dispose(){_phone.dispose();_code.dispose();_password.dispose();super.dispose();}
  void _error(){if(mounted)setState((){_busy=false;_message=profileText('Không xác thực được. Kiểm tra số điện thoại hoặc phương thức đã liên kết.','Verification failed. Check the phone or linked recovery method.');});}
  Future<void> _send()async{
    if(_busy||!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(_phone.text.trim())){_error();return;}
    setState((){_busy=true;_message='';});
    try{
      final user=_auth.currentUser;
      if(_link&&user?.uid!=widget.linkUid||!_link&&user!=null)throw StateError('Account changed');
      if(kIsWeb){
        _confirmation=_link?await user!.linkWithPhoneNumber(_phone.text.trim()):await _auth.signInWithPhoneNumber(_phone.text.trim());
        if(mounted)setState((){_sent=true;_busy=false;});
      }else{
        await _auth.verifyPhoneNumber(phoneNumber:_phone.text.trim(),
          verificationCompleted:(credential)async{
            // Only use the SDK-issued credential. Never consider a typed
            // number verified; automatic SMS verification is optional.
            if(!mounted)return;
            try{await _completeCredential(credential);}catch(_){_error();}
          },
          verificationFailed:(_)=>_error(),
          codeSent:(id,token){if(mounted)setState((){_verificationId=id;_sent=true;_busy=false;});},
          codeAutoRetrievalTimeout:(id){if(mounted)setState((){_verificationId=id;_sent=true;_busy=false;});});
      }
    }catch(_){_error();}
  }
  Future<void> _completeCredential(PhoneAuthCredential credential)async{
    if(!mounted||_verifying)return;
    _verifying=true;
    final user=_auth.currentUser;
    try{
      if(_link&&user?.uid!=widget.linkUid||!_link&&user!=null)throw StateError('Account changed');
      final result=_link?await user!.linkWithCredential(credential):await _auth.signInWithCredential(credential);
      await _complete(result);
    }finally{_verifying=false;}
  }
  Future<void> _complete(UserCredential result)async{
    final user=result.user;
    if(user==null)throw StateError('No user');
    if(_link){
      if(user.uid!=widget.linkUid||_auth.currentUser?.uid!=widget.linkUid)throw StateError('Account changed');
      await user.getIdToken(true);
      if(mounted)Navigator.of(context).pop(true);return;
    }
    // Do not use phone sign-in to reset a newly-created/unrelated identity.
    // Existing recovery must have a password provider and this verified phone.
    if(result.additionalUserInfo?.isNewUser==true||
      !user.providerData.any((p)=>p.providerId=='password')||user.phoneNumber!=_phone.text.trim()){
      if(result.additionalUserInfo?.isNewUser==true){try{await user.delete();}catch(_){}}
      await _auth.signOut();throw StateError('No linked recovery account');
    }
    if(mounted)setState((){_recoveredUid=user.uid;_busy=false;_message='';});
    else await _auth.signOut();
  }
  Future<void> _verify()async{
    if(_busy||!RegExp(r'^\d{6}$').hasMatch(_code.text.trim()))return;
    setState(()=>_busy=true);
    try{
      if(kIsWeb){
        if(_link&&_auth.currentUser?.uid!=widget.linkUid||!_link&&_auth.currentUser!=null)throw StateError('Account changed');
        await _complete(await _confirmation!.confirm(_code.text.trim()));
      }else await _completeCredential(PhoneAuthProvider.credential(verificationId:_verificationId!,smsCode:_code.text.trim()));
    }catch(_){_error();}
    finally{_code.clear();}
  }
  Future<void> _reset()async{
    if(_busy||_password.text.length<12)return;
    setState(()=>_busy=true);
    try{
      final user=_auth.currentUser;
      if(user==null||user.uid!=_recoveredUid||!user.providerData.any((p)=>p.providerId=='password'))throw StateError('Account changed');
      await user.updatePassword(_password.text);
      await _auth.signOut();
      if(mounted)Navigator.of(context).pop(true);
    }catch(_){_error();}
    finally{_password.clear();if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _cancel()async{
    if(!_link&&_recoveredUid!=null&&_auth.currentUser?.uid==_recoveredUid)await _auth.signOut();
    if(mounted)Navigator.of(context).pop(false);
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:false,child:Scaffold(
    appBar:AppBar(leading:IconButton(onPressed:_busy?null:_cancel,icon:const Icon(Icons.arrow_back)),
      title:Text(_link?profileText('Xác minh số điện thoại','Verify recovery phone'):profileText('Khôi phục bằng điện thoại','Recover by phone'))),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      if(RestApiConfig.localDemo)Text(profileText('Chỉ dùng số điện thoại kiểm thử trên Emulator. Không gửi SMS thật.','Use test phone numbers in the emulator only. No real SMS.')),
      if(_recoveredUid==null)...[
        TextField(controller:_phone,enabled:!_busy&&!_sent,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'+84…')),
        if(!_sent)FilledButton(onPressed:_busy?null:_send,child:Text(profileText('Gửi mã','Send code'))),
        if(_sent)...[
          TextField(controller:_code,enabled:!_busy,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:profileText('Mã SMS','SMS code'))),
          FilledButton(onPressed:_busy?null:_verify,child:Text(profileText('Xác minh','Verify'))),
        ],
      ]else...[
        TextField(controller:_password,enabled:!_busy,obscureText:true,decoration:InputDecoration(labelText:profileText('Mật khẩu mới (ít nhất 12 ký tự)','New password (at least 12 characters)'))),
        FilledButton(onPressed:_busy?null:_reset,child:Text(profileText('Đặt lại mật khẩu','Reset password'))),
      ],
      if(_busy)const LinearProgressIndicator(),
      if(_message.isNotEmpty)Text(_message,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])));
}
