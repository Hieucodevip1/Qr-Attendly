import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';

String attendanceUiText(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;

String attendanceCountdown(int seconds){
  final safe=seconds<0?0:seconds;
  return '${(safe~/60).toString().padLeft(2,'0')}:${(safe%60).toString().padLeft(2,'0')}';
}

class AttendanceStatusPill extends StatelessWidget{
  final String label;
  final WorkspaceTone tone;
  final IconData icon;
  const AttendanceStatusPill({super.key,required this.label,required this.tone,required this.icon});
  @override Widget build(BuildContext context){
    final color=workspaceToneColor(context,tone),p=AuthPalette.of(context);
    return Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
      decoration:BoxDecoration(color:Color.alphaBlend(color.withValues(alpha:.10),p.panel),
        borderRadius:BorderRadius.circular(8)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        Icon(icon,size:16,color:color),const SizedBox(width:6),
        Flexible(child:Text(label,style:TextStyle(color:color,fontWeight:FontWeight.w700,fontSize:12))),
      ]));
  }
}

/// Visual presentation only. The parent supplies a server-authorized token and
/// conservative countdowns; no client-side QR generation or renewal.
class AttendanceDynamicQrCard extends StatelessWidget{
  final String? token;
  final int remainingSeconds,qrSeconds;
  final VoidCallback? onRefresh;
  const AttendanceDynamicQrCard({super.key,required this.token,required this.remainingSeconds,
    required this.qrSeconds,this.onRefresh});

  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    final visible=token!=null&&qrSeconds>0&&remainingSeconds>0;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LayoutBuilder(builder:(context,bounds){
        final size=(bounds.maxWidth-20).clamp(0.0,272.0).toDouble();
        return Center(child:Container(
          key:const Key('v2-dynamic-qr-surface'),
          width:size+20,height:size+20,padding:const EdgeInsets.all(10),
          decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16),
            border:Border.all(color:p.border)),
          child:visible?Semantics(image:true,label:attendanceUiText('Mã QR điểm danh đang hiệu lực','Active attendance QR'),
            child:QrImageView(key:const Key('v2-active-qr'),data:token!,version:QrVersions.auto,
              size:size,backgroundColor:Colors.white,padding:const EdgeInsets.all(9)))
            :Center(child:Icon(Icons.qr_code_2, size:54,color:Colors.blueGrey.shade300)),
        ));
      }),
      const SizedBox(height:12),
      Text(attendanceCountdown(remainingSeconds),key:const Key('v2-session-countdown'),
        textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:32,
          fontFeatures:const [FontFeature.tabularFigures()])),
      Text(attendanceUiText('Thời gian còn lại của phiên','Session time remaining'),
        textAlign:TextAlign.center,style:TextStyle(color:p.muted,fontSize:12)),
      const SizedBox(height:12),
      if(visible)...[
        Text('${'attQrRefresh'.tr}: $qrSeconds s',textAlign:TextAlign.center,
          style:TextStyle(color:p.muted,fontWeight:FontWeight.w600)),
        const SizedBox(height:7),
        LinearProgressIndicator(value:(qrSeconds/20).clamp(0.0,1.0).toDouble(),minHeight:5,
          borderRadius:BorderRadius.circular(6),color:p.accent,backgroundColor:p.accentSoft),
      ]else Text(remainingSeconds>0?attendanceUiText('Mã cũ đã hết hạn. Đang chờ mã mới.','Previous code expired. Waiting for the new code.'):
        'attClosedState'.tr,key:const Key('v2-qr-unavailable'),textAlign:TextAlign.center,style:TextStyle(color:p.muted)),
      const SizedBox(height:12),
      OutlinedButton.icon(key:const Key('v2-qr-refresh'),onPressed:onRefresh,
        icon:const Icon(Icons.refresh),label:Text(attendanceUiText('Làm mới mã','Refresh code'))),
    ]);
  }
}

/// Retains only counts from the authorized lesson roster, never names, UIDs,
/// location coordinates or QR values.
class AttendanceLessonSnapshot{
  final int checkedIn,total;
  final DateTime receivedAt;
  const AttendanceLessonSnapshot({required this.checkedIn,required this.total,required this.receivedAt});
  factory AttendanceLessonSnapshot.fromRoster(AttendanceRoster roster,{required DateTime receivedAt}){
    final counts=roster.counts;
    return AttendanceLessonSnapshot(checkedIn:counts['present']!+counts['late']!,
      total:roster.students.length,receivedAt:receivedAt);
  }
}
class AttendanceSnapshotCard extends StatelessWidget{
  final AttendanceLessonSnapshot? snapshot;
  final bool loading,failed;
  final VoidCallback? onRefresh;
  const AttendanceSnapshotCard({super.key,this.snapshot,required this.loading,required this.failed,this.onRefresh});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      WorkspaceMetricGrid(metrics:[
        WorkspaceMetric(label:attendanceUiText('Đã điểm danh trong buổi','Checked in for lesson'),
          value:snapshot?.checkedIn.toString()??'—',icon:Icons.check_circle_outline,tone:WorkspaceTone.green),
        WorkspaceMetric(label:attendanceUiText('Tổng sinh viên','Total students'),
          value:snapshot?.total.toString()??'—',icon:Icons.groups_outlined),
      ]),
      if(loading)const Padding(padding:EdgeInsets.only(top:8),child:LinearProgressIndicator()),
      const SizedBox(height:7),
      if(snapshot!=null)Text('${attendanceUiText('Cập nhật lúc','Updated at')}: ${DateFormat('HH:mm:ss').format(snapshot!.receivedAt.toLocal())}',
        style:TextStyle(color:p.muted,fontSize:12)),
      if(failed)Text(attendanceUiText('Không tải được số liệu. Hãy thử làm mới.','Unable to load the counts. Please refresh.'),
        style:TextStyle(color:p.muted,fontSize:12)),
      if(snapshot==null&&!loading&&!failed)Text(attendanceUiText('Chưa tải số liệu chuyên cần của buổi.','Lesson counts not loaded.'),
        style:TextStyle(color:p.muted,fontSize:12)),
      Align(alignment:Alignment.centerRight,child:TextButton.icon(
        key:const Key('v2-count-refresh'),onPressed:onRefresh,icon:const Icon(Icons.refresh),
        label:Text(attendanceUiText('Cập nhật số liệu','Refresh counts')))),
    ]);
  }
}

/// Camera preview remains owned by the existing route and permission state.
/// This frame is decorative and never intercepts camera or permission events.
class AttendanceScanFrame extends StatelessWidget{
  final Widget preview;
  final bool ready;
  const AttendanceScanFrame({super.key,required this.preview,required this.ready});
  @override Widget build(BuildContext context){
    return LayoutBuilder(builder:(context,bounds){
      final height=(bounds.maxWidth*.98).clamp(210.0,360.0).toDouble();
      final target=(bounds.maxWidth*.68).clamp(96.0,228.0).toDouble();
      return ClipRRect(borderRadius:BorderRadius.circular(V2Design.cardRadius),child:SizedBox(
        key:const Key('v2-scan-frame'),height:height,child:Stack(fit:StackFit.expand,children:[
          preview,
          if(!ready)const ColoredBox(color:Colors.black,child:Center(child:CircularProgressIndicator())),
          if(ready)IgnorePointer(child:Center(child:SizedBox(
            width:target,height:target,child:CustomPaint(painter:_ScanCorners())))),
          if(ready)Positioned(left:12,right:12,bottom:10,child:IgnorePointer(child:Center(
            child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
              decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(16)),
              child:Text(attendanceUiText('Camera sẵn sàng','Camera ready'),textAlign:TextAlign.center,
                style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w600)))))),
        ])));
    });
  }
}
class _ScanCorners extends CustomPainter{
  @override void paint(Canvas canvas,Size size){
    final paint=Paint()..color=const Color(0xFF8EF2CD)..strokeWidth=4..strokeCap=StrokeCap.round..style=PaintingStyle.stroke;
    final length=size.shortestSide*.2,edge=3.0,w=size.width-edge,h=size.height-edge;
    for(final points in [
      [Offset(edge+length,edge),Offset(edge,edge),Offset(edge,edge+length)],
      [Offset(w-length,edge),Offset(w,edge),Offset(w,edge+length)],
      [Offset(edge,h-length),Offset(edge,h),Offset(edge+length,h)],
      [Offset(w,h-length),Offset(w,h),Offset(w-length,h)],
    ]){
      final path=Path()..moveTo(points[0].dx,points[0].dy)..lineTo(points[1].dx,points[1].dy)..lineTo(points[2].dx,points[2].dy);
      canvas.drawPath(path,paint);
    }
  }
  @override bool shouldRepaint(covariant _ScanCorners oldDelegate)=>false;
}

class AttendanceReceiptCard extends StatelessWidget{
  final AttendanceCheckIn receipt;
  final VoidCallback onDone,onAgain;
  const AttendanceReceiptCard({super.key,required this.receipt,required this.onDone,required this.onAgain});
  @override Widget build(BuildContext context){
    final p=AuthPalette.of(context),isLate=receipt.status=='late';
    final tone=isLate?WorkspaceTone.amber:WorkspaceTone.green,color=workspaceToneColor(context,tone);
    return V2Panel(key:const Key('v2-confirmed-receipt'),padding:const EdgeInsets.all(18),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Align(alignment:Alignment.center,child:CircleAvatar(radius:33,backgroundColor:color.withValues(alpha:.13),
          child:Icon(isLate?Icons.schedule:Icons.check_circle_outline,color:color,size:42))),
        const SizedBox(height:12),
        Text((receipt.kind=='supplemental'?'attSupplementalReceipt':isLate?'attLate':'attPresent').tr,
          textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800,fontSize:23)),
        const SizedBox(height:8),
        Text(attendanceUiText('Máy chủ đã ghi nhận điểm danh','Attendance confirmed by server'),
          textAlign:TextAlign.center,style:TextStyle(color:color,fontWeight:FontWeight.w600)),
        const SizedBox(height:14),
        WorkspaceScopeHeader(icon:Icons.menu_book_outlined,title:receipt.lessonTitle,
          scope:DateFormat('dd/MM/yyyy HH:mm:ss').format(receipt.recordedAt.toLocal())),
        if(receipt.kind=='supplemental')...[
          const SizedBox(height:10),
          Center(child:AttendanceStatusPill(label:(isLate?'attLate':'attPresent').tr,tone:tone,icon:isLate?Icons.schedule:Icons.check_circle_outline)),
          Padding(padding:const EdgeInsets.only(top:10),child:Text('attSupplementalReceiptHint'.tr,textAlign:TextAlign.center)),
        ],
        if(receipt.alreadyRecorded)Padding(padding:const EdgeInsets.only(top:10),child:Text('attAlreadyRecorded'.tr,textAlign:TextAlign.center)),
        const SizedBox(height:16),
        FilledButton(onPressed:onDone,child:Text('attDone'.tr)),
        TextButton(onPressed:onAgain,child:Text('attScanAgain'.tr)),
      ]));
  }
}
