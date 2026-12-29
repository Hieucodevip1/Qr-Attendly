import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The route owns this preview; removing it on pause, cancel, detection or
/// success disposes the camera. Signals are ignored after disposal.
class AttendanceCameraPreview extends StatefulWidget {
  final ValueChanged<String> onCode;
  final ValueChanged<MobileScannerException> onError;
  final VoidCallback onReady;
  const AttendanceCameraPreview({super.key,required this.onCode,required this.onError,required this.onReady});
  @override State<AttendanceCameraPreview> createState()=>_AttendanceCameraPreviewState();
}
class _AttendanceCameraPreviewState extends State<AttendanceCameraPreview> {
  final controller=MobileScannerController(formats:const [BarcodeFormat.qrCode]);
  bool ready=false,failed=false;
  @override void initState(){super.initState();controller.addListener(_changed);}
  void _changed(){
    if(ready||failed||!mounted)return;
    final value=controller.value;
    if(value.hasCameraPermission&&value.isRunning&&value.error==null){
      ready=true;
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&!failed)widget.onReady();});
    }
  }
  @override void dispose(){
    controller.removeListener(_changed);
    unawaited(controller.dispose());
    super.dispose();
  }
  @override Widget build(BuildContext context)=>MobileScanner(controller:controller,
    errorBuilder:(_,error,__){
      if(!failed){
        failed=true;
        WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onError(error);});
      }
      return const ColoredBox(color:Colors.black,child:Center(child:Icon(Icons.no_photography_outlined,color:Colors.white)));
    },onDetect:(capture){
      if(!mounted||!ready||failed||!controller.value.hasCameraPermission||controller.value.error!=null)return;
      for(final value in capture.barcodes){
        final code=value.rawValue;
        if(code!=null&&code.isNotEmpty){widget.onCode(code);break;}
      }
    });
}
