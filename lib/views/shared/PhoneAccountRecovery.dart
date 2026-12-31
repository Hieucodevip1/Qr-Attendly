import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/SchoolAccountSignIn.dart';

/// An entered phone number is never a recovery grant. Only an SMS credential
/// verified by Firebase and linked to the same UID can restore that account.
class PhoneAccountRecovery extends StatefulWidget {
  final String? linkUid;
  const PhoneAccountRecovery({super.key,this.linkUid});

  static bool get supported => kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override State<PhoneAccountRecovery> createState()=>_PhoneAccountRecoveryState();
}

class _PhoneAccountRecoveryState extends State<PhoneAccountRecovery> {
  final _resetForm=GlobalKey<FormState>();
  final _phone=TextEditingController(),_code=TextEditingController(),
      _password=TextEditingController(),_confirm=TextEditingController();
  ConfirmationResult? _confirmation;
  String? _verificationId,_recoveredUid,_sentPhone,_messageKey;
  int _attempt=0;
  bool _busy=false,_sent=false,_verifying=false,_success=false,_resetDone=false;
  FirebaseAuth get _auth=>FirebaseAuth.instance;
  bool get _link=>widget.linkUid!=null;

  @override void dispose(){
    _attempt++;
    _phone.dispose();_code.dispose();_password.dispose();_confirm.dispose();
    super.dispose();
  }

  void _feedback(String key,{bool success=false}){
    if(mounted)setState((){_messageKey=key;_success=success;});
  }
  void _failed([String key='authPhoneVerificationFailed']){
    if(mounted)setState((){_busy=false;_messageKey=key;_success=false;});
  }
  void _clear(){if(mounted&&_messageKey!=null)setState(()=>_messageKey=null);}
  bool _active(int attempt)=>mounted&&_attempt==attempt&&!_resetDone;
  bool get _expectedStartingAccount=>_link?_auth.currentUser?.uid==widget.linkUid:_auth.currentUser==null;

  Future<void> _send()async{
    if(_busy||_sent||!PhoneAccountRecovery.supported)return;
    final phone=_phone.text.trim();
    if(!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(phone)){_failed('authPhoneInvalid');return;}
    final attempt=++_attempt;
    _sentPhone=phone;
    setState((){_busy=true;_messageKey=null;});
    try{
      final user=_auth.currentUser;
      if(!_expectedStartingAccount)throw StateError('Account changed');
      if(kIsWeb){
        final result=_link?await user!.linkWithPhoneNumber(phone):await _auth.signInWithPhoneNumber(phone);
        if(_active(attempt)){
          _confirmation=result;
          setState((){_sent=true;_busy=false;});
          _feedback('authSmsSent',success:true);
        }
      }else{
        await _auth.verifyPhoneNumber(phoneNumber:phone,
          verificationCompleted:(credential)async{
            if(!_active(attempt)||_verifying||_recoveredUid!=null)return;
            try{await _completeCredential(credential,attempt);}
            catch(_){if(_active(attempt))_failed();}
          },
          verificationFailed:(_){if(_active(attempt)&&!_verifying&&_recoveredUid==null)_failed();},
          codeSent:(id,token){
            if(_active(attempt)&&!_verifying&&_recoveredUid==null){
              setState((){_verificationId=id;_sent=true;_busy=false;});
              _feedback('authSmsSent',success:true);
            }
          },
          codeAutoRetrievalTimeout:(id){
            if(_active(attempt)&&!_verifying&&_recoveredUid==null){
              setState((){_verificationId=id;_sent=true;_busy=false;});
            }
          });
      }
    }catch(_){if(_active(attempt))_failed();}
  }

  void _changePhone(){
    if(_busy||_verifying||_recoveredUid!=null)return;
    _attempt++;
    _code.clear();
    setState((){
      _sent=false;_verificationId=null;_confirmation=null;_sentPhone=null;_messageKey=null;
    });
  }

  Future<void> _completeCredential(PhoneAuthCredential credential,int attempt)async{
    if(!_active(attempt)||_verifying||_recoveredUid!=null)return;
    _verifying=true;
    setState(()=>_busy=true);
    try{
      final user=_auth.currentUser;
      if(!_expectedStartingAccount)throw StateError('Account changed');
      final result=_link?await user!.linkWithCredential(credential):await _auth.signInWithCredential(credential);
      await _complete(result,attempt);
    }finally{_verifying=false;}
  }

  Future<void> _complete(UserCredential result,int attempt)async{
    final user=result.user;
    if(user==null||_auth.currentUser?.uid!=user.uid)throw StateError('Account changed');
    if(_link){
      if(user.uid!=widget.linkUid||user.phoneNumber!=_sentPhone)throw StateError('Account changed');
      await user.getIdToken(true);
      if(_active(attempt)&&_auth.currentUser?.uid==widget.linkUid)Navigator.of(context).pop(true);
      return;
    }
    // Never use a newly created phone identity or a self-entered phone value
    // as a password recovery grant. Require the already-linked password provider.
    if(result.additionalUserInfo?.isNewUser==true||
      !user.providerData.any((p)=>p.providerId=='password')||user.phoneNumber!=_sentPhone){
      if(result.additionalUserInfo?.isNewUser==true&&_auth.currentUser?.uid==user.uid){
        try{await user.delete();}catch(_){}
      }
      if(_auth.currentUser?.uid==user.uid)await _auth.signOut();
      throw StateError('No linked recovery account');
    }
    if(_active(attempt))setState((){_recoveredUid=user.uid;_busy=false;_messageKey=null;});
    else if(_auth.currentUser?.uid==user.uid)await _auth.signOut();
  }

  Future<void> _verify()async{
    if(_busy||_verifying||!_sent)return;
    if(!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())){_failed('authSmsInvalid');return;}
    final attempt=_attempt;
    setState((){_busy=true;_messageKey=null;});
    try{
      if(kIsWeb){
        if(!_expectedStartingAccount||_confirmation==null)throw StateError('Account changed');
        _verifying=true;
        try{await _complete(await _confirmation!.confirm(_code.text.trim()),attempt);}
        finally{_verifying=false;}
      }else{
        if(_verificationId==null)throw StateError('Missing challenge');
        await _completeCredential(PhoneAuthProvider.credential(verificationId:_verificationId!,
          smsCode:_code.text.trim()),attempt);
      }
    }catch(_){if(_active(attempt))_failed();}
    finally{if(mounted)_code.clear();}
  }

  Future<void> _reset()async{
    if(_busy||_resetDone||_resetForm.currentState?.validate()!=true)return;
    setState((){_busy=true;_messageKey=null;});
    try{
      final user=_auth.currentUser;
      if(user==null||user.uid!=_recoveredUid||user.phoneNumber!=_sentPhone||
          !user.providerData.any((p)=>p.providerId=='password'))throw const QrApiException('ACCOUNT_CHANGED');
      await user.updatePassword(_password.text);
      if(mounted)setState(()=>_resetDone=true);
      if(_auth.currentUser?.uid==user.uid)await _auth.signOut();
      if(mounted)Navigator.of(context).pop(true);
    }on FirebaseAuthException catch(error){
      _failed(_resetDone?'authPasswordSignOutFailed':passwordActionMessageKey(error.code,localDemo:RestApiConfig.localDemo));
    }on QrApiException catch(error){
      _failed(passwordActionMessageKey(error.code));
    }catch(_){_failed(_resetDone?'authPasswordSignOutFailed':'authPasswordChangeFailed');}
    finally{
      if(mounted){
        if(_resetDone){_password.clear();_confirm.clear();}
        setState(()=>_busy=false);
      }
    }
  }

  Future<void> _cancel()async{
    if(_busy||_verifying)return;
    _attempt++;
    setState(()=>_busy=true);
    try{
      if(!_link&&_recoveredUid!=null&&_auth.currentUser?.uid==_recoveredUid)await _auth.signOut();
      if(mounted)Navigator.of(context).pop(_resetDone);
    }catch(_){_failed('authPasswordSignOutFailed');}
  }

  String? _validateNew(String value){
    final key=passwordValidationKey(value,minimum:ordinaryPasswordMinimum);
    return key?.trArgs(['$ordinaryPasswordMinimum']);
  }

  @override Widget build(BuildContext context)=>PopScope(canPop:false,child:AuthEntryShell(
    backEnabled:!_busy,onBack:_cancel,
    title:_link?profileText('Xác minh số điện thoại','Verify recovery phone'):profileText('Khôi phục mật khẩu','Recover password'),
    subtitle:_link?profileText('Xác minh số điện thoại khôi phục của tài khoản.','Verify your account recovery phone.'):
      profileText('Dùng số điện thoại đã xác minh để lấy lại tài khoản.','Use your verified phone number to recover your account.'),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!PhoneAccountRecovery.supported)
        AuthInlineFeedback(message:'authPhoneUnsupported'.tr)
      else ...[
        if(RestApiConfig.localDemo)Text(profileText('Chỉ dùng số điện thoại kiểm thử trên Emulator. Không gửi SMS thật.','Use test phone numbers in the emulator only. No real SMS.')),
        const SizedBox(height:12),
        if(_resetDone)...[
          AuthInlineFeedback(message:'authResetSuccess'.tr,success:true),
          FilledButton(onPressed:_busy?null:_cancel,child:Text('signIn'.tr)),
        ]else if(_recoveredUid==null)...[
          AuthTextField(controller:_phone,enabled:!_busy&&!_sent,keyboard:TextInputType.phone,
            label:profileText('Số điện thoại','Phone number'),hint:'+84…',icon:Icons.phone_outlined,
            onChanged:(_)=>_clear()),
          const SizedBox(height:16),
          if(!_sent)FilledButton(onPressed:_busy?null:_send,child:Text(profileText('Gửi mã','Send code'))),
          if(_sent)...[
            AuthTextField(controller:_code,enabled:!_busy,keyboard:TextInputType.number,
              label:profileText('Mã SMS','SMS code'),icon:Icons.pin_outlined,
              autofill:const [AutofillHints.oneTimeCode],onChanged:(_)=>_clear()),
            const SizedBox(height:16),
            FilledButton(onPressed:_busy?null:_verify,child:Text(profileText('Xác minh','Verify'))),
            TextButton(onPressed:_busy?null:_changePhone,child:Text('authChangePhone'.tr)),
          ],
        ]else...[
          Form(key:_resetForm,child:AutofillGroup(child:Column(
            crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              AuthPasswordField(controller:_password,label:'authNewPassword'.tr,isNew:true,enabled:!_busy,
                helper:'authPersonalPasswordPolicy'.trArgs(['$ordinaryPasswordMinimum']),validate:_validateNew),
              const SizedBox(height:16),
              AuthPasswordField(controller:_confirm,label:'authConfirmPassword'.tr,isNew:true,enabled:!_busy,
                validate:(v)=>v==_password.text?null:'authPasswordMismatch'.tr),
              const SizedBox(height:16),
              FilledButton(onPressed:_busy?null:_reset,child:Text(profileText('Đặt lại mật khẩu','Reset password'))),
            ],
          ))),
        ],
        if(_busy)const LinearProgressIndicator(),
        if(_messageKey!=null)Padding(padding:const EdgeInsets.only(top:12),child:
          AuthInlineFeedback(message:_messageKey!.tr,success:_success,onDismiss:_busy?null:_clear)),
      ],
    ])));
}
