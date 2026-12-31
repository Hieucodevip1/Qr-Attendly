import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/utils/timetable_document.dart';

/// No source document is uploaded. Only reviewed text is passed to the
/// existing authorized preview/import workflow.
class TimetableDocumentReviewPage extends StatefulWidget{
  const TimetableDocumentReviewPage({super.key});
  @override
  State<TimetableDocumentReviewPage> createState()=>_TimetableDocumentReviewPageState();
}
class _TimetableDocumentReviewPageState extends State<TimetableDocumentReviewPage>{
  final _text=TextEditingController();
  bool _busy=false,_confirmed=false;
  String? _message;
  @override
  void dispose(){_text.dispose();super.dispose();}
  Future<void> _pick()async{
    if(_busy||!timetableDocumentAvailable)return;
    setState((){_busy=true;_confirmed=false;_message=null;});
    try{
      final result=await FilePicker.pickFiles(type:FileType.custom,allowedExtensions:timetableDocumentTypes,
        withData:false);
      if(!mounted||result==null)return;
      final file=result.files.single;
      if(file.size<=0||file.size>timetableDocumentMaxBytes)throw const FormatException('Invalid document size.');
      final bytes=await file.xFile.readAsBytes();
      if(!mounted)return;
      final text=await recognizeTimetableDocument(bytes,file.extension?.toLowerCase()??'');
      if(mounted)setState(()=>_text.text=text);
    }catch(_){if(mounted)setState(()=>_message='documentReadError'.tr);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _continue(){
    final text=_text.text.trim();
    if(text.isEmpty||utf8.encode(text).length>128*1024){
      setState(()=>_message='documentReadError'.tr);return;
    }
    Navigator.pop(context,text);
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text('documentImport'.tr)),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        V2Notice(message:'documentOnDevice'.tr),const SizedBox(height:12),
        if(timetableDocumentAvailable)OutlinedButton.icon(onPressed:_busy?null:_pick,
          icon:const Icon(Icons.document_scanner_outlined),label:Text('documentChoose'.tr))
        else V2Notice(message:'documentPlatformFallback'.tr,tone:V2NoticeTone.warning),
        if(_busy)...[const LinearProgressIndicator(),Text('documentWorking'.tr)],
        const SizedBox(height:12),
        V2Section(title:'documentReviewText'.tr,children:[Semantics(label:'documentReviewText'.tr,child:TextField(controller:_text,enabled:!_busy,minLines:8,maxLines:15,maxLength:128*1024,
          autocorrect:false,enableSuggestions:false,onChanged:(_)=>setState(()=>_confirmed=false),
          decoration:const InputDecoration(border:OutlineInputBorder()))),
        if(_message!=null)V2Notice(message:_message!,tone:V2NoticeTone.danger),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:_confirmed,onChanged:_busy?null:(v)=>setState(()=>_confirmed=v??false),
          title:Text('documentReviewConfirm'.tr)),
        ]),
        FilledButton(onPressed:!_busy&&_confirmed?_continue:null,child:Text('documentUseText'.tr)),
      ]))))));
}
