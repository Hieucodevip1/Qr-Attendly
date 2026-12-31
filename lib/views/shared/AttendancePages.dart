import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/V2ActionDialog.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/AttendanceScanPermissions.dart';
import 'package:qr_attendly/views/shared/AttendanceCameraPreview.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/CameraPermissionFeedback.dart';
import 'package:qr_attendly/views/shared/AttendanceRecordsPage.dart';
import 'package:qr_attendly/views/shared/AttendanceV2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/services/WorkspaceRefresh.dart';

Widget _panel(AuthPalette p, Widget child) => V2Panel(child:child);

Widget _page(BuildContext context,String title,List<Widget> children,{Future<void> Function()? onRefresh}) {
  final p=AuthPalette.of(context);
  final list=ListView(padding:EdgeInsets.fromLTRB(WorkspaceLayout.pageInset(MediaQuery.sizeOf(context).width),14,WorkspaceLayout.pageInset(MediaQuery.sizeOf(context).width),24),
    physics:onRefresh==null?null:const AlwaysScrollableScrollPhysics(),children:children);
  return Scaffold(backgroundColor:p.background,
    appBar:AppBar(backgroundColor:p.panel,foregroundColor:p.ink,title:Text(title)),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),
      child:onRefresh==null?list:RefreshIndicator(color:p.accent,onRefresh:onRefresh,child:list)))));
}

class AttendanceLecturerPage extends StatefulWidget {
  final String uid,schoolId,lessonId,lessonTitle;
  final String lessonContext;
  const AttendanceLecturerPage({super.key,required this.uid,required this.schoolId,
    required this.lessonId,required this.lessonTitle,this.lessonContext=''});
  @override
  State<AttendanceLecturerPage> createState()=>_AttendanceLecturerPageState();
}

class _AttendanceLecturerPageState extends State<AttendanceLecturerPage> with WidgetsBindingObserver {
  QrApiClient? client;
  AttendanceRound? round;
  AttendanceLessonSnapshot? snapshot;
  String? _snapshotSession;
  bool snapshotLoading=false,snapshotFailed=false;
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
      if(mounted){
        setState((){_applyRound(result);message=null;error=false;});
        unawaited(_loadSnapshot());
      }
    } catch(e) {
      if(mounted)setState((){_applyRound(null);message=attendanceError(e);error=true;});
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
      if(mounted){setState(()=>_applyRound(result));unawaited(_loadSnapshot());}
    } catch(e) {
      if(mounted)setState((){if(workspaceAccessDenied(e)||e is QrApiException&&
        const {'LESSON_CANCELLED','SESSION_CHANGED','SESSION_CLOSED'}.contains(e.code))_applyRound(null);
        message=attendanceError(e);error=true;});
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
      if(mounted)setState(()=>_applyRound(result));
    } catch(e){
      if(mounted)setState((){if(workspaceAccessDenied(e)||e is QrApiException&&
        const {'LESSON_CANCELLED','SESSION_CHANGED','SESSION_CLOSED'}.contains(e.code))_applyRound(null);
        message=attendanceError(e);error=true;});
    } finally {
      if(mounted)setState(()=>working=false);
    }
  }

  void _applyRound(AttendanceRound? result){
    if(result==null||!result.active||result.sessionId!=round?.sessionId){
      snapshot=null;_snapshotSession=null;snapshotFailed=false;
    }
    round=result;
  }

  Future<void> _loadSnapshot({bool force=false})async{
    final id=round?.sessionId;
    if(!mounted||!active||id==null||!_foreground||ModalRoute.of(context)?.isCurrent!=true||
        snapshotLoading||(!force&&_snapshotSession==id))return;
    setState((){snapshotLoading=true;snapshotFailed=false;_snapshotSession=id;});
    try{
      requireAttendanceAccount(widget.uid);
      client??=attendanceClient(widget.uid);
      final raw=await client!.attendance(schoolId:widget.schoolId,action:'records-lesson',data:{'lessonId':widget.lessonId});
      requireAttendanceAccount(widget.uid);
      final roster=AttendanceRoster.fromJson(raw,schoolId:widget.schoolId,lessonId:widget.lessonId);
      if(mounted&&round?.sessionId==id&&active)setState(()=>
        snapshot=AttendanceLessonSnapshot.fromRoster(roster,receivedAt:DateTime.now()));
    }catch(e){
      if(mounted&&round?.sessionId==id)setState((){
        // Never keep a previously loaded count following an access failure.
        snapshot=null;snapshotFailed=true;
        if(workspaceAccessDenied(e)){_applyRound(null);message=attendanceError(e);error=true;}
      });
    }finally{if(mounted)setState(()=>snapshotLoading=false);}
  }

  Future<void> _refreshPage()async{
    await refresh();
    if(mounted)await _loadSnapshot(force:true);
  }

  Future<void> _openRoster()async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
      AttendanceLessonRecordsPage(uid:widget.uid,schoolId:widget.schoolId,lessonId:widget.lessonId,
        lessonTitle:widget.lessonTitle)));
    if(mounted)await _refreshPage();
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

  Widget _settingLabel(AuthPalette p,IconData icon,String title,String value)=>Row(children:[
    Icon(icon,color:p.accent,size:20),const SizedBox(width:10),
    Expanded(child:Text(title,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600))),
    Text(value,style:TextStyle(color:p.accent,fontWeight:FontWeight.w800)),
  ]);
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final colors=V2Design.of(context);
    final busy=working||polling;
    final token=round?.qr;
    final qrRemaining=remaining(round?.qrExpiresAt);
    return _page(context,'attLecturerTitle'.tr,[
      if(active)...[
        Center(child:AttendanceStatusPill(
          label:(round?.kind=='supplemental'?'attSupplementalState':'attOpenState').tr,
          tone:WorkspaceTone.green,icon:Icons.check_circle_outline)),
        const SizedBox(height:9),
        Text(widget.lessonTitle,textAlign:TextAlign.center,
          style:TextStyle(color:p.ink,fontSize:23,fontWeight:FontWeight.w800)),
        const SizedBox(height:7),
        if(widget.lessonContext.isNotEmpty)Text(widget.lessonContext,textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:13))
        else Text('attLecturerIntro'.tr,textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:12)),
        const SizedBox(height:15),
        _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          AttendanceDynamicQrCard(token:token,remainingSeconds:remaining(round?.expiresAt),
            qrSeconds:qrRemaining,onRefresh:busy?null:refresh),
          Text('${'attRadius'.tr}: ${round?.radius} m',textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
          if(RestApiConfig.localDemo&&token!=null&&qrRemaining>0)
            OutlinedButton.icon(onPressed:() async{
              await Clipboard.setData(ClipboardData(text:token));
              if(mounted)setState((){message='attCopied'.tr;error=false;});
            },icon:const Icon(Icons.copy),label:Text('attCopyDemoQr'.tr)),
        ])),
        const SizedBox(height:12),
        AttendanceSnapshotCard(snapshot:snapshot,loading:snapshotLoading,failed:snapshotFailed,
          onRefresh:snapshotLoading||busy?null:()=>_loadSnapshot(force:true)),
        const SizedBox(height:8),
        OutlinedButton.icon(key:const Key('v2-open-roster'),onPressed:busy?null:_openRoster,
          icon:const Icon(Icons.fact_check_outlined),label:Text('recRoster'.tr)),
        const SizedBox(height:8),
        FilledButton.icon(key:const Key('v2-close-attendance'),onPressed:busy?null:close,
          style:FilledButton.styleFrom(backgroundColor:colors.danger,foregroundColor:Theme.of(context).brightness==Brightness.dark?colors.background:Colors.white),
          icon:const Icon(Icons.stop_circle_outlined),label:Text('attClose'.tr)),
      ]else...[
        WorkspaceScopeHeader(icon:Icons.qr_code_2,title:widget.lessonTitle,scope:widget.lessonContext.isNotEmpty?widget.lessonContext:'attLecturerIntro'.tr),
        if(widget.lessonContext.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text('attLecturerIntro'.tr,style:TextStyle(color:p.muted,fontSize:12))),
        const SizedBox(height:14),
        _panel(p,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          AttendanceStatusPill(
            label:phase==null?(busy?attendanceUiText('Đang kiểm tra phiên','Checking session'):
              attendanceUiText('Chưa xác định trạng thái phiên','Session status unavailable')):
              (phase==AttendancePhase.early?'attTooEarly':phase==AttendancePhase.ended?'attEnded':
                phase==AttendancePhase.supplemental?'attOpenSupplemental':
                round?.sessionId==null?'attReady':'attClosedState').tr,
            icon:canOpen?Icons.schedule:Icons.info_outline,
            tone:canOpen?WorkspaceTone.blue:WorkspaceTone.neutral),
          const SizedBox(height:16),
          if(phase==AttendancePhase.supplemental) ...[
            Text('attExtensionHint'.tr,style:TextStyle(color:p.muted)),
            const SizedBox(height:8),
            TextField(controller:reason,enabled:!busy,maxLength:200,maxLines:1,
              decoration:InputDecoration(labelText:'attExtensionReason'.tr,border:const OutlineInputBorder())),
            const SizedBox(height:8),
          ],
          _settingLabel(p,Icons.location_on_outlined,'attRadius'.tr,'$radius m'),
          Slider(value:radius.toDouble(),min:20,max:150,divisions:26,label:'$radius m',
            onChanged:busy?null:(v)=>setState(()=>radius=v.round())),
          _settingLabel(p,Icons.timer_outlined,'attDuration'.tr,'$duration min'),
          Slider(value:duration.toDouble(),min:1,max:10,divisions:9,label:'$duration min',
            onChanged:busy?null:(v)=>setState((){duration=v.round();if(lateAfter>duration)lateAfter=duration;})),
          _settingLabel(p,Icons.schedule,'attLateAfter'.tr,'$lateAfter min'),
          Slider(value:lateAfter.toDouble(),min:0,max:duration.toDouble(),divisions:duration,label:'$lateAfter min',
            onChanged:busy?null:(v)=>setState(()=>lateAfter=v.round())),
          if(RestApiConfig.localDemo) CheckboxListTile(contentPadding:EdgeInsets.zero,value:demo,
            onChanged:busy?null:(v)=>setState(()=>demo=v??false),title:Text('attDemoPosition'.tr)),
          V2Notice(message:'attLocationConsent'.tr),
          const SizedBox(height:12),
          FilledButton.icon(key:const Key('v2-open-attendance'),onPressed:busy||!canOpen?null:open,
            icon:const Icon(Icons.qr_code),label:Text((phase==AttendancePhase.supplemental?'attOpenSupplemental':'attOpen').tr)),
        ])),
        const SizedBox(height:12),
        OutlinedButton.icon(key:const Key('v2-open-roster'),onPressed:busy?null:_openRoster,
          icon:const Icon(Icons.fact_check_outlined),label:Text('recRoster'.tr)),
      ],
      if(working)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator()),
      if(message!=null) Padding(padding:const EdgeInsets.symmetric(vertical:12),
        child:V2Notice(message:message!,tone:error?V2NoticeTone.danger:V2NoticeTone.success)),
      if(error||MediaQuery.sizeOf(context).width>=700)TextButton.icon(onPressed:busy?null:_refreshPage,
        icon:const Icon(Icons.refresh),label:Text('workspaceRefresh'.tr)),
    ],onRefresh:_refreshPage);
  }
}

typedef AttendancePreviewBuilder=Widget Function(ValueChanged<String> onCode,
  ValueChanged<MobileScannerException> onError,VoidCallback onReady);
typedef AttendanceSubmit=Future<AttendanceCheckIn> Function(String code,bool demo,bool Function() active);

class AttendanceStudentPage extends StatefulWidget {
  final String uid,schoolId;
  final String? lessonId,lessonTitle;
  final String lessonContext;
  final AttendanceScanPermissions permissions;
  final AttendancePreviewBuilder? previewBuilder;
  final AttendanceSubmit? submitForTest;
  final VoidCallback? onHome;
  const AttendanceStudentPage({super.key,required this.uid,required this.schoolId,
    this.lessonId,this.lessonTitle,this.lessonContext='',this.permissions=const AttendanceScanPermissions(),
    this.previewBuilder,this.submitForTest,this.onHome});
  @override State<AttendanceStudentPage> createState()=>_AttendanceStudentPageState();
}

class _AttendanceStudentPageState extends State<AttendanceStudentPage> with WidgetsBindingObserver {
  QrApiClient? client;
  AttendanceCheckIn? result;
  final pasted=TextEditingController();
  bool busy=false,scanning=false,demo=false,_preparing=false,_ready=false,_cameraFailed=false,_foreground=true;
  String? message;
  bool _disclosing=false,_explained=false;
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
    if(busy||_preparing||_disclosing||_cameraFailed||!_routeCurrent||!_foreground)return;
    if(!_explained){
      _disclosing=true;
      final granted=await widget.permissions.alreadyGranted();
      if(!_routeCurrent){_disclosing=false;return;}
      if(!granted){
        final allowed=await showDialog<bool>(context:context,barrierColor:const Color(0x80081224),
          builder:(ctx)=>V2ActionDialog(title:attendanceUiText('Cho phép quyền để quét QR','Allow permissions to scan QR'),
            description:attendanceUiText('Camera đọc mã QR. Vị trí chỉ được lấy khi gửi điểm danh; thiết bị sẽ yêu cầu quyền cần thiết.','Camera reads QR codes. Location is acquired only on submission; your device will request the required permissions.'),children:[
              V2Panel(shadow:false,child:Column(children:[
                V2Heading(title:'Camera',subtitle:attendanceUiText('Đọc mã QR của buổi học','Read the lesson QR code'),leading:const V2IconBox(icon:Icons.camera_alt_outlined,size:38)),
                const Divider(height:24),
                V2Heading(title:attendanceUiText('Vị trí','Location'),subtitle:attendanceUiText('Kiểm tra phạm vi điểm danh','Check attendance range'),leading:const V2IconBox(icon:Icons.location_on_outlined,size:38)),
              ])),
              const SizedBox(height:12),
              FilledButton.icon(key:const Key('v2-scan-permission-allow'),onPressed:()=>Navigator.pop(ctx,true),
                icon:const Icon(Icons.check),label:Text(attendanceUiText('Cho phép trong khi sử dụng','Allow while using'))),
              const SizedBox(height:7),
              OutlinedButton(key:const Key('v2-scan-permission-deny'),onPressed:()=>Navigator.pop(ctx,false),
                child:Text(attendanceUiText('Không cho phép','Do not allow'))),
            ]));
        if(!mounted)return;
        _disclosing=false;
        if(allowed!=true){if(_routeCurrent)Navigator.maybePop(context);return;}
      }
      _disclosing=false;_explained=true;
    }
    if(!_routeCurrent||!_foreground)return;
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
      if(_routeCurrent&&generation==_generation){
        setState((){result=checkIn;pasted.clear();busy=false;});
        final home=await showDialog<bool>(context:context,barrierColor:const Color(0x80081224),
          builder:(ctx)=>V2ActionDialog(title:attendanceUiText('Điểm danh thành công','Attendance confirmed'),
            description:attendanceUiText('Máy chủ đã ghi nhận điểm danh.','Attendance confirmed by server.'),
            children:[AttendanceReceiptCard(receipt:checkIn,compact:true,returnsHome:widget.onHome!=null,onDone:()=>Navigator.pop(ctx,true),onAgain:()=>Navigator.pop(ctx,false))]));
        if(mounted&&home==true&&_routeCurrent)_goHome();
      }
    }on QrApiException catch(e){
      if(_routeCurrent&&generation==_generation){
        if(['LOCATION_DENIED','LOCATION_PERMANENTLY_DENIED','LOCATION_DISABLED'].contains(e.code)&&!_desktopTest)
          _failPermission(e);
        else setState(()=>message=attendanceError(e));
      }
    }catch(e){if(_routeCurrent&&generation==_generation)setState(()=>message=attendanceError(e));}
    finally{if(mounted&&generation==_generation)setState(()=>busy=false);}
  }

  void _goHome(){
    Navigator.of(context).pop();widget.onHome?.call();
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
      V2Heading(title:attendanceUiText('Điểm danh bằng QR','QR attendance'),
        trailing:RestApiConfig.localDemo?V2Badge(label:'Demo',color:p.muted):null),
      const SizedBox(height:6),
      Text(widget.lessonTitle??attendanceUiText('Kiểm tra mã trong phiên học hiện tại.','Verify the QR code in the current session.'),style:TextStyle(color:p.muted,fontSize:13)),
      const SizedBox(height:14),
      AttendanceScanFrame(ready:showCamera&&_ready,waiting:busy||_preparing,preview:showCamera?
        (widget.previewBuilder??(onCode,onError,onReady)=>AttendanceCameraPreview(
          onCode:onCode,onError:onError,onReady:onReady))((value)=>unawaited(submit(value)),_cameraError,()=>unawaited(_cameraReady())):
          const ColoredBox(color:Color(0xFF111D2B))),
      const SizedBox(height:12),
      V2Panel(child:V2Heading(title:attendanceUiText('Vị trí điểm danh','Attendance location'),
        subtitle:demo?attendanceUiText('Tọa độ mô phỏng · Chỉ demo','Synthetic coordinates · Demo only'):
          attendanceUiText('Kiểm tra khi gửi điểm danh','Checked upon submission'),
        leading:const V2IconBox(icon:Icons.location_on_outlined,size:40),
        trailing:V2Badge(key:const Key('v2-location-status'),label:showCamera&&_ready?attendanceUiText('Sẵn sàng','Ready'):attendanceUiText('Chờ kiểm tra','Pending'),
          color:showCamera&&_ready?V2Design.of(context).success:p.muted))),
      if(RestApiConfig.localDemo)CheckboxListTile(contentPadding:EdgeInsets.zero,value:demo,
        onChanged:busy||_preparing?null:(v)=>setState(()=>demo=v??false),title:Text('attDemoPosition'.tr)),
      if(_desktopTest)...[
        const SizedBox(height:8),
        ExpansionTile(title:Text(attendanceUiText('Nhập mã QR thử nghiệm','Enter demo QR token')),children:[
          Text(attendanceUiText('Dùng mã phiên hợp lệ từ giảng viên trong emulator; không tạo điểm danh mẫu.','Use a valid lecturer session token in the emulator; no simulated check-in.')),
          TextField(controller:pasted,enabled:!busy,decoration:InputDecoration(labelText:'attPasteDemoQr'.tr)),
          OutlinedButton(onPressed:busy?null:()=>submit(pasted.text.trim(),pastedDemo:true),
            child:Text(attendanceUiText('Quét mã','Scan code'))),
        ]),
      ],
      const SizedBox(height:12),
      if(receipt!=null&&!busy)FilledButton.icon(onPressed:_goHome,icon:Icon(widget.onHome!=null?Icons.home_outlined:Icons.arrow_back),label:Text(widget.onHome!=null?attendanceUiText('Về trang chủ','Back to home'):attendanceUiText('Quay lại','Go back')))
      else FilledButton.icon(onPressed:busy||_preparing||_cameraFailed?null:_desktopTest?()=>submit(pasted.text.trim(),pastedDemo:true):showCamera?null:startCamera,
        icon:const Icon(Icons.qr_code_scanner),label:Text(busy?attendanceUiText('Đang xác minh…','Verifying…'):
          showCamera&&_ready?attendanceUiText('Đang quét mã','Scanning code'):attendanceUiText('Quét mã','Scan code'))),
      if(showCamera||_preparing)Padding(padding:const EdgeInsets.only(top:8),
        child:OutlinedButton(onPressed:_cancel,child:Text('cancel'.tr))),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:AuthInlineFeedback(message:message!)),
      const SizedBox(height:10),
      Text(attendanceUiText('Mã QR và vị trí được xác minh bởi máy chủ.','The QR code and location are verified by the server.'),textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:12)),
    ]);
  }
}
