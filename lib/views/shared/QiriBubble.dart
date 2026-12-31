import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/QiriFace.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

const qiriEnabledKey='qiriBubbleEnabled';
const qiriPositionKey='qiriBubblePosition';

class QiriPreferences {
  static bool enabled(){
    try{return GetStorage().read(qiriEnabledKey)!=false;}catch(_){return true;}
  }
  static Offset position(){
    try{
      final raw=GetStorage().read(qiriPositionKey);
      if(raw is List&&raw.length==2&&raw[0] is num&&raw[1] is num){
        final x=(raw[0] as num).toDouble(),y=(raw[1] as num).toDouble();
        if(x.isFinite&&y.isFinite)return Offset(x.clamp(0,1).toDouble(),y.clamp(0,1).toDouble());
      }
    }catch(_){}
    return const Offset(1,.83);
  }
  static String? term(String uid,String school,String role){
    try{return GetStorage().read<String>('qiriTerm:$uid:$school:$role');}catch(_){return null;}
  }
  static Future<void> saveTerm(String uid,String school,String role,String term)async{
    try{await GetStorage().write('qiriTerm:$uid:$school:$role',term);}catch(_){}
  }
  static Future<void> saveEnabled(bool value)async{
    try{await GetStorage().write(qiriEnabledKey,value);}catch(_){}
  }
  static Future<void> savePosition(Offset value)async{
    try{await GetStorage().write(qiriPositionKey,[value.dx,value.dy]);}catch(_){}
  }
}

/// Mounted only on the authenticated home tab (never a global overlay).
class QiriBubble extends StatefulWidget {
  const QiriBubble({super.key,required this.child,required this.open,required this.hide,this.initialPosition});
  final Widget child;
  final VoidCallback open,hide;
  final Offset? initialPosition;
  @override State<QiriBubble> createState()=>_QiriBubbleState();
}
class _QiriBubbleState extends State<QiriBubble> {
  late Offset _position=widget.initialPosition??QiriPreferences.position();
  bool _dragging=false;
  static const size=48.0;
  String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,limits){
    final width=(limits.maxWidth-size-16).clamp(1.0,double.infinity).toDouble();
    final height=(limits.maxHeight-size-16).clamp(1.0,double.infinity).toDouble();
    return Stack(children:[
      widget.child,
      Positioned(left:8+_position.dx*width,top:8+_position.dy*height,
        child:GestureDetector(
          key:const Key('qiri-bubble'),
          onPanStart:(_)=>setState(()=>_dragging=true),
          onPanUpdate:(event)=>setState(()=>_position=Offset(
            (_position.dx+event.delta.dx/width).clamp(0,1).toDouble(),
            (_position.dy+event.delta.dy/height).clamp(0,1).toDouble())),
          onPanCancel:()=>setState(()=>_dragging=false),
          onPanEnd:(_){
            if(_position.dy>.88&&(_position.dx-.5).abs()*width<58){setState(()=>_dragging=false);widget.hide();return;}
            setState((){_dragging=false;_position=Offset(_position.dx<.5?0:1,_position.dy);});
            QiriPreferences.savePosition(_position);
          },
          child:SizedBox(width:size,height:size,child:FloatingActionButton(
            heroTag:null,tooltip:_t('Mở trợ lý QIRI','Open QIRI assistant'),
            backgroundColor:const Color(0xFFE4F2FF),
            foregroundColor:Colors.white,shape:const CircleBorder(),elevation:3,
            onPressed:widget.open,child:const QiriFace(size:40))),
        )),
      if(_dragging)Positioned(bottom:6,left:0,right:0,child:Center(
        child:Semantics(label:_t('Kéo vào dấu X để ẩn QIRI','Drag onto X to hide QIRI'),
          child:const Material(key:Key('qiri-hide-target'),color:Color(0xFFC4384D),shape:CircleBorder(),
            elevation:3,child:SizedBox(width:48,height:48,child:Icon(Icons.close,color:Colors.white,size:25)))))),
    ]);
  });
}
