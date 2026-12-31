import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/utils/auth_password_policy.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';

/// Runs the supplied same-account verification and password update while the
/// dialog remains open. Errors are inline; secrets are never returned as a
/// navigation result, persisted or logged.
class PasswordUpdateDialog extends StatefulWidget {
  final String title, action;
  final bool needsCurrent;
  final Future<void> Function(String? current, String next) submit;
  const PasswordUpdateDialog({super.key, required this.title, required this.action,
    required this.needsCurrent, required this.submit});

  @override
  State<PasswordUpdateDialog> createState() => _PasswordUpdateDialogState();
}

class _PasswordUpdateDialogState extends State<PasswordUpdateDialog> {
  final _form=GlobalKey<FormState>();
  final _current=TextEditingController(),_next=TextEditingController(),_confirm=TextEditingController();
  bool _busy=false;
  String? _error;

  @override void dispose(){
    _current.dispose();_next.dispose();_confirm.dispose();super.dispose();
  }

  String? _validate(String value) {
    final key = passwordValidationKey(value, minimum: ordinaryPasswordMinimum);
    if (key != null) return key.trArgs(['$ordinaryPasswordMinimum']);
    if (widget.needsCurrent && value == _current.text) return 'authPasswordSame'.tr;
    return null;
  }

  Future<void> _save() async {
    if(_busy||_form.currentState?.validate()!=true)return;
    setState((){_busy=true;_error=null;});
    try{
      await widget.submit(widget.needsCurrent?_current.text:null,_next.text);
      if(mounted){
        _current.clear();_next.clear();_confirm.clear();
        Navigator.of(context).pop(true);
      }
    }on FirebaseAuthException catch(error){
      if(mounted)setState(()=>_error=passwordActionMessageKey(error.code,localDemo:RestApiConfig.localDemo));
    }on QrApiException catch(error){
      if(mounted)setState(()=>_error=passwordActionMessageKey(error.code,localDemo:RestApiConfig.localDemo));
    }catch(_){
      if(mounted)setState(()=>_error='authPasswordChangeFailed');
    }finally{
      if(mounted){_current.clear();setState(()=>_busy=false);}
    }
  }

  @override Widget build(BuildContext context)=>PopScope(
    canPop:!_busy,
    child:AlertDialog(
      title:V2Heading(title:widget.title,leading:const V2IconBox(icon:Icons.lock_outline_rounded)),scrollable:true,
      insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:24),
      contentPadding:const EdgeInsets.fromLTRB(20,14,20,12),
      content:SizedBox(width:420,child:Form(key:_form,child:AutofillGroup(child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(widget.needsCurrent)...[
            AuthPasswordField(v2Label:true,controller:_current,label:'authCurrentPassword'.tr,enabled:!_busy),
            const SizedBox(height:16),
          ],
          AuthPasswordField(v2Label:true,controller:_next,label:'authNewPassword'.tr,isNew:true,enabled:!_busy,
            helper:'authPersonalPasswordPolicy'.trArgs(['$ordinaryPasswordMinimum']),validate:_validate),
          const SizedBox(height:16),
          AuthPasswordField(v2Label:true,controller:_confirm,label:'authConfirmPassword'.tr,isNew:true,enabled:!_busy,
            validate:(v)=>v==_next.text?null:'authPasswordMismatch'.tr),
          if(_error!=null)...[
            const SizedBox(height:12),
            AuthInlineFeedback(message:_error!.tr,onDismiss:_busy?null:()=>setState(()=>_error=null)),
          ],
          if(_busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
        ],
      )))),
      actions:[
        TextButton(onPressed:_busy?null:()=>Navigator.of(context).pop(false),child:Text('cancel'.tr)),
        FilledButton(onPressed:_busy?null:_save,child:Text(widget.action)),
      ],
    ),
  );
}
