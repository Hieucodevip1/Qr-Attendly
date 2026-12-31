import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';

/// Shared V2 modal for consent and account actions. The caller owns all
/// state transitions; closing the dialog never implies consent.
class V2ActionDialog extends StatelessWidget {
  const V2ActionDialog({super.key,required this.title,required this.description,
    required this.children,this.showClose=true});
  final String title,description;
  final List<Widget> children;
  final bool showClose;

  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Dialog(insetPadding:const EdgeInsets.symmetric(horizontal:22,vertical:18),
      backgroundColor:p.surface,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(22)),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),
        child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,12,20,20),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Center(child:Container(width:36,height:4,decoration:BoxDecoration(color:p.line,borderRadius:BorderRadius.circular(4)))),
            Row(children:[
              Expanded(child:Text(title,style:TextStyle(color:p.ink,fontSize:21,fontWeight:FontWeight.w800))),
              if(showClose)IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close),
                tooltip:MaterialLocalizations.of(context).closeButtonTooltip),
            ]),
            if(description.isNotEmpty)...[
              Text(description,style:TextStyle(color:p.muted,fontSize:13,height:1.5)),
              const SizedBox(height:16),
            ],
            ...children,
          ]))));
  }
}
