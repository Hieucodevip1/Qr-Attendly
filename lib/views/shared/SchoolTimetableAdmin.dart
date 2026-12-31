import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/utils/smart_timetable_file.dart';
import 'package:qr_attendly/views/shared/TimetableDocumentReviewPage.dart';
import 'package:qr_attendly/views/shared/SmartTimetableImportPage.dart';
import 'package:qr_attendly/views/shared/LessonChangePages.dart';

class SchoolTimetableAdmin extends StatefulWidget {
  final String uid, schoolId, schoolName;
  const SchoolTimetableAdmin({super.key, required this.uid,
    required this.schoolId, required this.schoolName});

  @override
  State<SchoolTimetableAdmin> createState() => _SchoolTimetableAdminState();
}

class _SchoolTimetableAdminState extends State<SchoolTimetableAdmin> {
  static const header = 'sessionId,semester,courseCode,title,room,startAt,endAt,lecturerUid,studentUids,'
      'academicYear,sectionCode,classCode,groupCode,lecturerName,credits,periodStart,periodEnd,academicWeek';
  final zone = TextEditingController(text: RestApiConfig.localDemo ? 'Asia/Ho_Chi_Minh' : '');
  final csv = TextEditingController(text: header);
  QrApiClient? client;
  bool busy = false;
  Map<String, dynamic>? preview, roster;
  String? message;
  bool failed = false;

  Future<Map<String, dynamic>> call(String action) async {
    final auth = FirebaseAuth.instance;
    if (auth.currentUser?.uid != widget.uid) throw const QrApiException('ACCOUNT_CHANGED');
    client ??= QrApiClient(baseUrl: RestApiConfig.baseUrl, tokenProvider: (refresh) async {
      final user = auth.currentUser;
      if (user?.uid != widget.uid) throw const QrApiException('ACCOUNT_CHANGED');
      final token = await user!.getIdToken(refresh);
      if (auth.currentUser?.uid != widget.uid) throw const QrApiException('ACCOUNT_CHANGED');
      return token;
    });
    final result = await client!.timetable(schoolId: widget.schoolId, action: action,
      csv: csv.text, timeZone: zone.text.trim());
    if (auth.currentUser?.uid != widget.uid) throw const QrApiException('ACCOUNT_CHANGED');
    return result;
  }

  void invalidate() => setState(() { preview = null; message = null; });
  Future<void> run(String action) async {
    if (busy) return;
    setState(() { busy = true; message = null; failed = false; if(action != 'roster') preview = null; });
    try {
      final result = await call(action);
      if (!mounted) return;
      setState(() {
        if (action == 'roster') {
          roster = result;
        } else if (action == 'preview') {
          if (result['published'] != false) throw const FormatException('Invalid preview.');
          preview = result;
        } else {
          if (result['published'] != true) throw const FormatException('Invalid publish response.');
          message = 'ttPublished'.tr + ' (${result['count']})';
          csv.text = header;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        failed = true;
        message = e is QrApiException && e.message != null ? e.message
          : (action == 'import' ? 'ttPublishUncertain' : 'ttError').tr;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick() async {
    if (busy) return;
    setState(() { busy = true; message = null; });
    try {
      final result = await FilePicker.pickFiles(type: FileType.custom,
        allowedExtensions: ['csv', 'tsv', 'txt', 'xlsx'], withData: true);
      if (!mounted || result == null) return;
      final file = result.files.single;
      final xlsx=file.extension?.toLowerCase()=='xlsx';
      if (file.bytes == null || file.size > (xlsx?2*1024*1024:100000)) throw const FormatException('Invalid file.');
      final content=xlsx?officialTimetableXlsxToCsv(file.bytes!):utf8.decode(file.bytes!);
      if(utf8.encode(content).length>100000)throw const FormatException('Invalid file.');
      setState(() { csv.text = content; preview = null; });
    } catch (_) {
      if(mounted) setState(() { failed = true; message = 'ttFileError'.tr; });
    } finally {
      if(mounted) setState(() => busy = false);
    }
  }

  Future<void> document()async{
    if(busy)return;
    final currentZone=zone.text.trim();
    if(currentZone.isNotEmpty&&currentZone!='Asia/Ho_Chi_Minh'){
      setState((){failed=true;message='documentTimezoneError'.tr;});return;
    }
    final reviewed=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const TimetableDocumentReviewPage()));
    if(!mounted||reviewed==null)return;
    final result=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>PrintedTimetablePage(
      initialSchool:widget.schoolName,initialText:reviewed,documentMode:true,official:true)));
    if(!mounted||result==null)return;
    setState((){zone.text='Asia/Ho_Chi_Minh';csv.text=result;preview=null;message=null;failed=false;});
  }

  void sample() {
    // The demo school is in Asia/Ho_Chi_Minh; use a fixed local afternoon slot.
    // Date arithmetic here is only for the synthetic example, never real imports.
    final localDay = DateTime.now().toUtc().add(const Duration(days: 2, hours: 7));
    final start = DateTime.utc(localDay.year, localDay.month, localDay.day, 6);
    final end = start.add(const Duration(hours: 1, minutes: 40));
    csv.text = '$header\ntrial-${start.millisecondsSinceEpoch},HK1,IT101,Flutter Demo,B202,${start.toIso8601String()},${end.toIso8601String()},demo-api-lecturer,demo-api-student,2026-2027,DEMO-IT101-01,DEMO-IT01,01,Demo Lecturer,3,6,7,';
    invalidate();
  }

  @override
  void dispose() {
    client?.close(); zone.dispose(); csv.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final members = roster?['members'] as List? ?? [];
    final rows = preview?['sessions'] as List? ?? [];
    return PopScope(canPop: !busy, child: AuthShell(workspace:true,child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        V2Heading(title:'ttAdmin'.tr,subtitle:widget.schoolName,leading:const V2IconBox(icon:Icons.calendar_month_outlined)),
        const SizedBox(height: 12),
        if (!RestApiConfig.configured) V2DataState(icon:Icons.cloud_off_outlined,title:'dashboardScheduleUnavailable'.tr)
        else ...[
          OutlinedButton.icon(onPressed:busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
            LessonChangeAuditPage(uid:widget.uid,schoolId:widget.schoolId,schoolName:widget.schoolName))),
            icon:const Icon(Icons.history),label:Text('lessonChangeAudit'.tr)),
          const SizedBox(height:12),
          V2Notice(message:'ttIntro'.tr),
          const SizedBox(height: 14),
          OutlinedButton.icon(onPressed: busy ? null : () => run('roster'),
            icon: const Icon(Icons.groups_outlined), label: Text('ttRoster'.tr)),
          if (roster != null) ...[
            for (final member in members) Padding(padding: const EdgeInsets.symmetric(vertical: 4),
              child: SelectableText("${member['role'].toString().tr} · ${member['uid']}")),
            if (roster?['truncated'] == true) Text('ttTruncated'.tr),
          ],
          const SizedBox(height: 12),
          V2Section(title:Get.locale?.languageCode=='vi'?'Nguồn lịch học':'Timetable source',children:[TextField(controller: zone, enabled: !busy, onChanged: (_) => invalidate(),
            decoration: const InputDecoration(labelText: 'Time zone (IANA)', hintText: 'Asia/Ho_Chi_Minh', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          Text('ttColumns'.tr,style:TextStyle(color:p.muted)),
          Text('ttExtendedColumns'.tr, style: TextStyle(color: p.muted, fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: busy ? null : pick, icon: const Icon(Icons.upload_file), label: Text('ttChoose'.tr)),
            OutlinedButton.icon(onPressed:busy?null:document,icon:const Icon(Icons.document_scanner_outlined),label:Text('documentImport'.tr)),
            if (RestApiConfig.localDemo && widget.schoolId == 'demo-api-school')
              OutlinedButton(onPressed: busy ? null : sample, child: Text('ttSample'.tr)),
          ]),
          const SizedBox(height: 8),
          TextField(controller: csv, enabled: !busy, minLines: 5, maxLines: 10,
            onChanged: (_) => invalidate(), decoration: const InputDecoration(labelText: 'CSV / TSV', border: OutlineInputBorder())),
          ]),
          const SizedBox(height: 12),
          if (busy) const LinearProgressIndicator(),
          FilledButton(onPressed: busy ? null : () => run('preview'),
            style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
            child: Text('ttPreview'.tr)),
          if (preview != null) ...[
            const SizedBox(height: 12),
            V2Heading(title:"${'ttPreview'.tr} · ${preview!['count']}",leading:const V2IconBox(icon:Icons.fact_check_outlined)),
            for (final row in rows) Padding(padding: const EdgeInsets.symmetric(vertical: 6),
              child: V2Panel(child:Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text("${row['courseCode']} · ${row['title']}", style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                Text([
                  row['room'], row['semester'], row['academicYear'], row['sectionCode'],
                  row['groupCode'], row['lecturerName'],
                  if (row['periodStart'] != null && row['periodEnd'] != null)
                    "${'ttPeriod'.tr} ${row['periodStart']}–${row['periodEnd']}",
                ].where((v) => v != null && v.toString().isNotEmpty).join(' · '),
                  style: TextStyle(color: p.muted)),
                Text("${row['startAt']} – ${row['endAt']}\n${'student'.tr}: ${row['studentCount']}",
                  style: TextStyle(color: p.muted)),
              ]))),
            FilledButton(onPressed: busy ? null : () => run('import'),
              style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
              child: Text('ttPublish'.tr)),
          ],
          if (message != null) Padding(padding: const EdgeInsets.only(top: 12),
            child: V2Notice(message:message!,tone:failed?V2NoticeTone.danger:V2NoticeTone.success)),
        ],
      ],
    )));
  }
}
