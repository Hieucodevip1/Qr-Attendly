import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/AttendanceScanPermissions.dart';
import 'package:qr_attendly/views/shared/AttendanceCameraPreview.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/CameraPermissionFeedback.dart';
import 'package:qr_attendly/views/shared/AttendanceRecordsPage.dart';

Widget _panel(AuthPalette p, Widget child) => Container(
  padding:const EdgeInsets.all(17),
  decoration:BoxDecoration(color:p.panel,border:Border.all(color:p.border),
    borderRadius:BorderRadius.circular(18)),child:child);

Widget _page(BuildContext context,String title,List<Widget> children,{Future<void> Function()? onRefresh}) {
  final p=AuthPalette.of(context);
  final list=ListView(padding:const EdgeInsets.all(18),
    physics:onRefresh==null?null:const AlwaysScrollableScrollPhysics(),children:children);
  return Scaffold(backgroundColor:p.background,
    appBar:AppBar(backgroundColor:p.background,foregroundColor:p.ink,title:Text(title)),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),
      child:onRefresh==null?list:RefreshIndicator(color:p.accent,onRefresh:onRefresh,child:list)))));
}

class AttendanceLecturerPage extends StatefulWidget {
  final String uid,schoolId,lessonId,lessonTitle;
  const AttendanceLecturerPage({super.key,required this.uid,required this.schoolId,
    required this.lessonId,required this.lessonTitle});
  @override
  State<AttendanceLecturerPage> createState()=>_AttendanceLecturerPageState();
}

class _AttendanceLecturerPageState extends State<AttendanceLecturerPage> with WidgetsBindingObserver {
  QrApiClient? client;
  AttendanceRound? round;
  Timer? timer;
  final clock=Stopwatch();
  final reason=TextEditingController();
  DateTime? anchor;
  int radius=50,duration=5,lateAfter=2;
  bool working=false,polling=false,demo=false,_foreground=true;
  String? message;
  bool error=false;

  DateTime get serverEstimate => (anchor??DateTime.now().toUtc()).add(clock.elapsed);
  int remaining(DateTime? end) {
    if(end==null)return 0;
    final ms=end.difference(serverEstimate).inMilliseconds;
    return ms<=0?0:(ms/1000).ceil();
  }
  bool get active => round?.active==true&&remaining(round?.expiresAt)>0;
  AttendancePhase? get phase => round?.availability?.phase(serverEstimate);
  bool get canOpen => phase==AttendancePhase.ready||phase==AttendancePhase.supplemental;

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)refresh();});
    timer=Timer.periodic(const Duration(seconds:1),(_){
      if(!mounted||!_foreground||ModalRoute.of(context)?.isCurrent!=true||round==null)return;
      setState((){});
      if(round?.active==true&&!working&&!polling&&(clock.elapsed.inSeconds>=5 || remaining(round?.qrExpiresAt)<=1))refresh();
    });
  }

  Future<AttendanceRound> call(String action,Map<String,dynamic> fields) async {
    requireAttendanceAccount(widget.uid);
    client??=attendanceClient(widget.uid);
    final request=Stopwatch()..start();
    final json=await client!.attendance(schoolId:widget.schoolId,action:action,
      data:{'lessonId':widget.lessonId,...fields});
    requireAttendanceAccount(widget.uid);
    final result=AttendanceRound.fromJson(json,expectedLesson:widget.lessonId);
    // Use a monotonic clock and conservatively account for round-trip latency.
    // The backend remains authoritative even if the device clock is wrong.
    anchor=result.serverNow.add(request.elapsed);
    clock..reset()..start();
    return result;
  }

  Future<void> refresh() async {
    if(working||polling||!_foreground)return;
    setState(()=>polling=true);
    try {
      final result=await call('status',{});
      if(mounted)setState((){round=result; message=null;error=false;});
    } catch(e) {
      if(mounted)setState((){round=null;message=attendanceError(e);error=true;});
    } finally {
      if(mounted)setState(()=>polling=false);
    }
  }

  Future<void> open() async {
    if(working||polling||!canOpen)return;
    if(phase==AttendancePhase.supplemental&&reason.text.trim().length<3){
      setState((){message='attErr_EXTENSION_REASON_REQUIRED'.tr;error=true;});
      return;
    }
    setState((){working=true;message=null;error=false;});
    try {
      final location=await captureAttendanceLocation(demo:demo);
      if(!mounted)return;
      final result=await call('open',{'radius':radius,'durationMinutes':duration,
        'lateAfterMinutes':lateAfter,if(reason.text.trim().isNotEmpty)'reason':reason.text.trim(),...location});
      if(mounted)setState(()=>round=result);
    } catch(e) {
      if(mounted)setState((){message=attendanceError(e);error=true;});
    } finally {
      if(mounted)setState(()=>working=false);
    }
  }

  Future<void> close() async {
    final id=round?.sessionId;
    if(id==null||working||polling)return;
    setState((){working=true;message=null;error=false;});
    try {
      final result=await call('close',{'sessionId':id});
      if(mounted)setState(()=>round=result);
    } catch(e){
      if(mounted)setState((){message=attendanceError(e);error=true;});
    } finally {
      if(mounted)setState(()=>working=false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _foreground=state==AppLifecycleState.resumed;
    if(_foreground&&mounted&&ModalRoute.of(context)?.isCurrent==true){
      setState((){});unawaited(refresh());
    }
  }
  @override
  void dispose(){WidgetsBinding.instance.removeObserver(this);timer?.cancel();client?.close();clock.stop();reason.dispose();super.dispose();}

  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final busy=working||polling;
    final token=round?.qr;
    final qrRemaining=remaining(round?.qrExpiresAt);
    return _page(context,'attLecturerTitle'.tr,[
      Text(widget.lessonTitle,style:TextStyle(color:p.ink,fontSize:23,fontWeight:FontWeight.w800)),
      const SizedBox(height:8),
      Text('attLecturerIntro'.tr,style:TextStyle(color:p.muted)),
      const SizedBox(height:15),
      if(active) _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Icon(Icons.circle,color:Colors.green,size:12),const SizedBox(width:7),
          Expanded(child:Text((round?.kind=='supplemental'?'attSupplementalState':'attOpenState').tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800))),
          Text('${remaining(round?.expiresAt)} s',style:TextStyle(color:p.accent,fontWeight:FontWeight.w800)),
        ]),
        const SizedBox(height:14),
        if(token!=null&&qrRemaining>0)
          Center(child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(
            color:Colors.white,borderRadius:BorderRadius.circular(12)),
            child:QrImageView(data:token,version:QrVersions.auto,size:220,backgroundColor:Colors.white)))
        else const Center(child:Padding(padding:EdgeInsets.all(35),child:CircularProgressIndicator())),
        const SizedBox(height:12),
        Text('${'attQrRefresh'.tr}: $qrRemaining s',textAlign:TextAlign.center,
          style:TextStyle(color:p.muted,fontWeight:FontWeight.w600)),
        const SizedBox(height:8),
        LinearProgressIndicator(value:(qrRemaining/20).clamp(0.0,1.0).toDouble()),
        const SizedBox(height:12),
        Text('${'attRadius'.tr}: ${round?.radius} m',style:TextStyle(color:p.muted)),
        if(RestApiConfig.localDemo&&token!=null&&qrRemaining>0)
          OutlinedButton.icon(onPressed:() async{
            await Clipboard.setData(ClipboardData(text:token));
            if(mounted)setState((){message='attCopied'.tr;error=false;});
          },icon:const Icon(Icons.copy),label:Text('attCopyDemoQr'.tr)),
        FilledButton(onPressed:busy?null:close,
          style:FilledButton.styleFrom(backgroundColor:Colors.red.shade700,foregroundColor:Colors.white),
          child:Text('attClose'.tr)),
      ])) else _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text((phase==AttendancePhase.early?'attTooEarly':phase==AttendancePhase.ended?'attEnded':
          phase==AttendancePhase.supplemental?'attOpenSupplemental':
          round?.sessionId==null?'attReady':'attClosedState').tr,
          style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:18)),
        const SizedBox(height:10),
        if(phase==AttendancePhase.supplemental) ...[
          Text('attExtensionHint'.tr,style:TextStyle(color:p.muted)),
          const SizedBox(height:8),
          TextField(controller:reason,enabled:!busy,maxLength:200,maxLines:1,
            decoration:InputDecoration(labelText:'attExtensionReason'.tr,border:const OutlineInputBorder())),
          const SizedBox(height:8),
        ],
        Text('${'attRadius'.tr}: $radius m',style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
        Slider(value:radius.toDouble(),min:20,max:150,divisions:26,label:'$radius m',
          onChanged:busy?null:(v)=>setState(()=>radius=v.round())),
        Text('${'attDuration'.tr}: $duration min',style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
        Slider(value:duration.toDouble(),min:1,max:10,divisions:9,
          onChanged:busy?null:(v)=>setState((){duration=v.round();if(lateAfter>duration)lateAfter=duration;})),
        Text('${'attLateAfter'.tr}: $lateAfter min',style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
        Slider(value:lateAfter.toDouble(),min:0,max:duration.toDouble(),divisions:duration,
          onChanged:busy?null:(v)=>setState(()=>lateAfter=v.round())),
        if(RestApiConfig.localDemo) CheckboxListTile(contentPadding:EdgeInsets.zero,value:demo,
          onChanged:busy?null:(v)=>setState(()=>demo=v??false),title:Text('attDemoPosition'.tr)),
        Text('attLocationConsent'.tr,style:TextStyle(color:p.muted,fontSize:12)),
        const SizedBox(height:12),
        FilledButton.icon(onPressed:busy||!canOpen?null:open,
          style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
          icon:const Icon(Icons.qr_code),label:Text((phase==AttendancePhase.supplemental?'attOpenSupplemental':'attOpen').tr)),
      ])),
      if(working)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator()),
      if(message!=null) Padding(padding:const EdgeInsets.symmetric(vertical:12),
        child:Text(message!,style:TextStyle(color:error?Colors.red:p.accent))),
      OutlinedButton.icon(onPressed:busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
        AttendanceLessonRecordsPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:widget.lessonId,
          lessonTitle:widget.lessonTitle))),
        style:OutlinedButton.styleFrom(backgroundColor:p.panel,foregroundColor:p.accent,
          side:BorderSide(color:p.muted)),
        icon:const Icon(Icons.fact_check_outlined),label:Text('recRoster'.tr)),
      if(error||MediaQuery.sizeOf(context).width>=700)TextButton.icon(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr)),
    ],onRefresh:refresh);
  }
}

typedef AttendancePreviewBuilder=Widget Function(ValueChanged<String> onCode,
  ValueChanged<MobileScannerException> onError,VoidCallback onReady);
typedef AttendanceSubmit=Future<AttendanceCheckIn> Function(String code,bool demo,bool Function() active);

class AttendanceStudentPage extends StatefulWidget {
  final String uid,schoolId;
  final String? lessonId,lessonTitle;
  final AttendanceScanPermissions permissions;
  final AttendancePreviewBuilder? previewBuilder;
  final AttendanceSubmit? submitForTest;
  const AttendanceStudentPage({super.key,required this.uid,required this.schoolId,
    this.lessonId,this.lessonTitle,this.permissions=const AttendanceScanPermissions(),
    this.previewBuilder,this.submitForTest});
  @override State<AttendanceStudentPage> createState()=>_AttendanceStudentPageState();
}

class _AttendanceStudentPageState extends State<AttendanceStudentPage> with WidgetsBindingObserver {
  QrApiClient? client;
  AttendanceCheckIn? result;
  final pasted=TextEditingController();
  bool busy=false,scanning=false,demo=false,_preparing=false,_ready=false,_cameraFailed=false,_foreground=true;
  String? message;
  int _generation=0;
  bool get _routeCurrent=>mounted&&ModalRoute.of(context)?.isCurrent==true;
  bool get _desktopTest=>RestApiConfig.localDemo&&!widget.permissions.supportsCamera;

  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!_desktopTest)unawaited(startCamera());
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.inactive&&_preparing)return;
    _foreground=state==AppLifecycleState.resumed;
    // Permission system dialogs may temporarily make the app inactive.
    // Do not restart or issue another permission request during preflight.
    if(!_foreground&&mounted&&scanning&&_ready&&!_preparing){
      _generation++;
      setState((){scanning=false;_ready=false;message='attScanPaused'.tr;});
    }
  }

  void _failPermission(QrApiException error){
    if(!_routeCurrent||_cameraFailed)return;
    _generation++;
    setState((){_cameraFailed=true;_preparing=false;scanning=false;_ready=false;message=attendanceError(error);});
    returnFromScanPermissionFailure(context,error);
  }

  Future<void> startCamera() async {
    if(busy||_preparing||_cameraFailed||!_routeCurrent||!_foreground)return;
    final generation=++_generation;
    setState((){_preparing=true;scanning=false;_ready=false;message=null;result=null;});
    try{
      await widget.permissions.camera();
      if(!_routeCurrent||generation!=_generation)return;
      if(widget.permissions.nativeCameraPermission){
        // Android asks camera first, then location. No preview until both grants.
        await widget.permissions.location();
        if(!_routeCurrent||generation!=_generation)return;
      }
      if(!_foreground){
        setState((){message='attScanPaused'.tr;});return;
      }
      setState((){scanning=true;_ready=widget.permissions.nativeCameraPermission;});
    }on QrApiException catch(e){if(generation==_generation)_failPermission(e);}
    catch(_){if(generation==_generation)_failPermission(const QrApiException('CAMERA_UNAVAILABLE'));}
    finally{if(mounted&&generation==_generation)setState(()=>_preparing=false);}
  }

  // On platforms where MobileScanner owns camera permission, wait until it is
  // running, then request location before accepting the first barcode.
  Future<void> _cameraReady()async{
    if(!_routeCurrent||_cameraFailed||_ready||_preparing||!scanning)return;
    final generation=_generation;
    setState(()=>_preparing=true);
    try{
      await widget.permissions.location();
      if(!_routeCurrent||generation!=_generation)return;
      setState((){_ready=_foreground;scanning=_foreground;if(!_foreground)message='attScanPaused'.tr;});
    }on QrApiException catch(e){if(generation==_generation)_failPermission(e);}
    catch(_){if(generation==_generation)_failPermission(const QrApiException('LOCATION_UNAVAILABLE'));}
    finally{if(mounted&&generation==_generation)setState(()=>_preparing=false);}
  }

  void _cameraError(MobileScannerException error){
    if(!_routeCurrent||_cameraFailed)return;
    _generation++;
    setState((){_cameraFailed=true;scanning=false;_ready=false;_preparing=false;});
    returnFromCameraFailure(context,error);
  }

  Future<AttendanceCheckIn> _send(String qr,bool demo,bool Function() active)async{
    requireAttendanceAccount(widget.uid);
    // Never reuse GPS from a previous attempt or collect it while previewing.
    final coords=await captureAttendanceLocation(demo:demo,requestPermission:_desktopTest);
    if(!active())throw const QrApiException('SCAN_CANCELLED');
    final deviceId=await installationAttendanceId();
    if(!active())throw const QrApiException('SCAN_CANCELLED');
    requireAttendanceAccount(widget.uid);
    client??=attendanceClient(widget.uid);
    final response=await client!.attendance(schoolId:widget.schoolId,action:'check-in',
      data:{'qr':qr,'deviceId':deviceId,...coords,if(widget.lessonId!=null)'lessonId':widget.lessonId});
    requireAttendanceAccount(widget.uid);
    return AttendanceCheckIn.fromJson(response,expectedLesson:widget.lessonId);
  }

  Future<void> submit(String qr,{bool pastedDemo=false}) async {
    if(busy||_preparing||_cameraFailed||!_routeCurrent||!_foreground||
       (pastedDemo?!_desktopTest:!scanning||!_ready))return;
    if(!validAttendanceQr(qr)){
      setState(()=>message='attErr_INVALID_QR'.tr);return;
    }
    final generation=++_generation;
    bool active()=>_routeCurrent&&_foreground&&generation==_generation;
    setState((){busy=true;scanning=false;_ready=false;message=null;result=null;});
    try{
      final checkIn=await (widget.submitForTest??_send)(qr,demo,active);
      if(_routeCurrent&&generation==_generation)setState((){result=checkIn;pasted.clear();});
    }on QrApiException catch(e){
      if(_routeCurrent&&generation==_generation){
        if(['LOCATION_DENIED','LOCATION_PERMANENTLY_DENIED','LOCATION_DISABLED'].contains(e.code)&&!_desktopTest)
          _failPermission(e);
        else setState(()=>message=attendanceError(e));
      }
    }catch(e){if(_routeCurrent&&generation==_generation)setState(()=>message=attendanceError(e));}
    finally{if(mounted&&generation==_generation)setState(()=>busy=false);}
  }

  void _cancel(){
    _generation++;
    if(_routeCurrent)Navigator.maybePop(context);
  }

  @override void dispose(){
    _generation++;WidgetsBinding.instance.removeObserver(this);client?.close();pasted.dispose();super.dispose();
  }

  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context),receipt=result;
    final showCamera=scanning&&ModalRoute.of(context)?.isCurrent==true;
    return _page(context,'attStudentTitle'.tr,[
      if(widget.lessonTitle!=null)Text(widget.lessonTitle!,style:TextStyle(color:p.ink,fontSize:21,fontWeight:FontWeight.w800)),
      const SizedBox(height:10),
      if(receipt==null)_panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('attStudentIntro'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600)),
        const SizedBox(height:10),Text('attScanPermissionHint'.tr,style:TextStyle(color:p.muted,fontSize:12)),
        if(RestApiConfig.localDemo)CheckboxListTile(contentPadding:EdgeInsets.zero,value:demo,
          onChanged:busy||_preparing?null:(v)=>setState(()=>demo=v??false),title:Text('attDemoPosition'.tr)),
        const SizedBox(height:12),
        if(showCamera)...[
          ClipRRect(borderRadius:BorderRadius.circular(14),child:SizedBox(height:320,
            child:Stack(fit:StackFit.expand,children:[
              (widget.previewBuilder??(onCode,onError,onReady)=>AttendanceCameraPreview(
                onCode:onCode,onError:onError,onReady:onReady))(
                  (value)=>unawaited(submit(value)),_cameraError,()=>unawaited(_cameraReady())),
              if(!_ready)const ColoredBox(color:Colors.black,child:Center(child:CircularProgressIndicator())),
              if(_ready)IgnorePointer(child:Center(child:Container(width:200,height:200,
                decoration:BoxDecoration(border:Border.all(color:Colors.white,width:2),
                  borderRadius:BorderRadius.circular(18))))),
            ]))),
          Text((_ready?'attScanHint':'attScanPreparing').tr,textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
          OutlinedButton(onPressed:_cancel,child:Text('cancel'.tr)),
        ]else if(!_desktopTest&&!busy&&!_preparing&&!_cameraFailed)
          FilledButton.icon(onPressed:startCamera,icon:const Icon(Icons.qr_code_scanner),label:Text('attStartCamera'.tr)),
        if(_desktopTest)...[
          Text('attDesktopDemoOnly'.tr),
          TextField(controller:pasted,enabled:!busy,decoration:InputDecoration(labelText:'attPasteDemoQr'.tr)),
          OutlinedButton(onPressed:busy?null:()=>submit(pasted.text.trim(),pastedDemo:true),child:Text('attSubmitDemoQr'.tr)),
        ],
      ])),
      if(busy||_preparing)const Padding(padding:EdgeInsets.symmetric(vertical:16),child:LinearProgressIndicator()),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(receipt!=null)_panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Icon(receipt.status=='late'?Icons.schedule:Icons.check_circle,color:receipt.status=='late'?Colors.orange:Colors.green,size:52),
        const SizedBox(height:10),
        Text((receipt.kind=='supplemental'?'attSupplementalReceipt':receipt.status=='late'?'attLate':'attPresent').tr,
          textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:23)),
        const SizedBox(height:8),Text(receipt.lessonTitle,textAlign:TextAlign.center,style:TextStyle(color:p.ink)),
        Text(DateFormat('dd/MM/yyyy HH:mm:ss').format(receipt.recordedAt.toLocal()),textAlign:TextAlign.center),
        if(receipt.kind=='supplemental')Text('attSupplementalReceiptHint'.tr,textAlign:TextAlign.center),
        if(receipt.alreadyRecorded)Text('attAlreadyRecorded'.tr,textAlign:TextAlign.center),
        FilledButton(onPressed:()=>Navigator.maybePop(context),child:Text('attDone'.tr)),
        if(_desktopTest)TextButton(onPressed:()=>setState(()=>result=null),child:Text('attScanAgain'.tr))
        else TextButton(onPressed:startCamera,child:Text('attScanAgain'.tr)),
      ])),
    ]);
  }
}
