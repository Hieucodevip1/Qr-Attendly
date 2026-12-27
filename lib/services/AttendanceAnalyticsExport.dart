import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/AttendanceRecord.dart';

typedef AnalyticsTranslate=String Function(String key);
const _main='http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel='http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _packageRel='http://schemas.openxmlformats.org/package/2006/relationships';
const _decl='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
String _xml(Object? value){
  var text=value?.toString()??'';
  // Encode Excel escape sequences literally, strip forbidden XML controls,
  // then escape markup. Inline string cells never execute spreadsheet formulas.
  text=text.replaceAllMapped(RegExp(r'_x[0-9A-Fa-f]{4}_'),(m)=>'_x005F_${m.group(0)!.substring(1)}');
  return text.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'),' ')
    .replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
    .replaceAll('"','&quot;').replaceAll("'",'&apos;');
}
String _column(int n){
  var name='';
  for(var i=n+1;i>0;i=(i-1)~/26){name=String.fromCharCode(65+(i-1)%26)+name;}
  return name;
}
String _sheet(List<List<Object?>> rows,Set<int> headers){
  final xml=StringBuffer('$_decl<worksheet xmlns="$_main"><cols>'
    '<col min="1" max="1" width="32" customWidth="1"/>'
    '<col min="2" max="4" width="24" customWidth="1"/>'
    '<col min="5" max="20" width="17" customWidth="1"/></cols><sheetData>');
  for(var i=0;i<rows.length;i++){
    xml.write('<row r="${i+1}">');
    final cells=rows[i];
    for(var j=0;j<cells.length;j++){
      final value=cells[j],ref='${_column(j)}${i+1}',style=headers.contains(i)?' s="1"':'';
      if(value==null){xml.write('<c r="$ref"$style/>');}
      else if(value is num){xml.write('<c r="$ref"$style><v>$value</v></c>');}
      else{xml.write('<c r="$ref"$style t="inlineStr"><is><t xml:space="preserve">${_xml(value)}</t></is></c>');}
    }
    xml.write('</row>');
  }
  xml.write('</sheetData></worksheet>');
  return xml.toString();
}
const _styles='$_decl<styleSheet xmlns="$_main">'
  '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font></fonts>'
  '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
  '<fill><patternFill patternType="solid"><fgColor rgb="FF2457A7"/><bgColor indexed="64"/></patternFill></fill></fills>'
  '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
  '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
  '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
  '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs>'
  '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';

/// A genuine Office Open XML workbook, created locally from authorized report
/// data. No student identities are included in the school representative file.
Uint8List buildAttendanceWorkbook(AnalyticsReport report,{required String schoolId,required String role,
  required String schoolName,required AnalyticsTranslate tr,String? groupId}){
  if(!report.complete||report.meta==null||!['lecturer','school_admin'].contains(role))
    throw StateError('Complete authorized staff report required.');
  final selected=groupId==null?report.groups.values.toList():
    [if(report.groups.containsKey(groupId))report.groups[groupId]!];
  if(groupId!=null&&selected.isEmpty)throw StateError('Unknown class.');
  selected.sort((a,b)=>a.courseCode.compareTo(b.courseCode)!=0?a.courseCode.compareTo(b.courseCode):
    a.sectionCode.compareTo(b.sectionCode));
  final total=AnalyticsTotals();
  for(final group in selected){total.add(group.totals);}
  final meta=report.meta!;
  final summary=<List<Object?>>[
    [tr('analyticsTitle'),schoolName.isEmpty?schoolId:schoolName],
    [tr('analyticsAcademicYear'),report.term.academicYear.isEmpty?'${tr('analyticsLegacyYear')} ${report.term.legacyYear}':report.term.academicYear],
    [tr('ttSemester'),report.term.semester],
    [tr('analyticsSource'),tr(meta.source=='demo'?'apiScheduleDemo':'ttManual')],
    [tr('analyticsGeneratedAt'),meta.generatedAt.toIso8601String()],
    [tr('analyticsWarningThreshold'),meta.warningPercent],
    [tr('analyticsMinCounted'),meta.minCounted],
    [tr('analyticsRateHint')],
    if(total.unavailable>0)[tr('analyticsUnavailable'),total.unavailable],
    [],
  ];
  final headers=<String>[tr('ttCourseCode'),tr('ttSectionCode'),tr('analyticsCourse'),tr('analyticsOccurrence'),
    tr('analyticsLessons'),tr('analyticsCancelled'),tr('analyticsMakeups'),tr('analyticsUnavailable'),
    for(final status in AttendanceRecord.statuses)tr('recStatus_$status'),tr('analyticsRatePercent')];
  final headerRow=summary.length;
  summary.add(headers);
  List<Object?> totalsRow(AnalyticsTotals t)=>[t.lessons,t.cancelled,t.makeups,t.unavailable,
    for(final k in AttendanceRecord.statuses)t.counts[k],t.rate];
  summary.add([tr('analyticsTotal'),'','','',...totalsRow(total)]);
  for(final group in selected){
    summary.add([group.courseCode,group.sectionCode,group.title,group.occurrenceId,...totalsRow(group.totals)]);
  }
  final sheets=<String>[_sheet(summary,{headerRow})],names=<String>['Summary'];
  if(role=='lecturer'){
    final details=<List<Object?>>[
      [tr('ttCourseCode'),tr('ttSectionCode'),tr('analyticsOccurrence'),tr('analyticsStudentUid'),tr('analyticsStudentName'),
        for(final k in AttendanceRecord.statuses)tr('recStatus_$k'),tr('analyticsRatePercent'),tr('analyticsWarning')],
    ];
    for(final group in selected){
      final students=group.students.values.toList()..sort((a,b)=>a.name.compareTo(b.name)!=0?a.name.compareTo(b.name):a.uid.compareTo(b.uid));
      for(final row in students){
        final rate=group.totals.unavailable>0?null:row.rate;
        details.add([group.courseCode,group.sectionCode,group.occurrenceId,row.uid,row.name,
          for(final k in AttendanceRecord.statuses)row.counts[k],rate,
          rate!=null&&row.counted>=meta.minCounted&&rate<meta.warningPercent?tr('analyticsWarning'):'']);
      }
    }
    sheets.add(_sheet(details,{0}));names.add('Students');
  }
  final archive=Archive();
  void file(String name,String content)=>archive.addFile(ArchiveFile.string(name,content));
  file('[Content_Types].xml','$_decl<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '${List.generate(sheets.length,(i)=>'<Override PartName="/xl/worksheets/sheet${i+1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join()}'
    '</Types>');
  file('_rels/.rels','$_decl<Relationships xmlns="$_packageRel"><Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/></Relationships>');
  file('xl/workbook.xml','$_decl<workbook xmlns="$_main" xmlns:r="$_rel"><sheets>'
    '${List.generate(names.length,(i)=>'<sheet name="${names[i]}" sheetId="${i+1}" r:id="rId${i+1}"/>').join()}'
    '</sheets></workbook>');
  file('xl/_rels/workbook.xml.rels','$_decl<Relationships xmlns="$_packageRel">'
    '${List.generate(sheets.length,(i)=>'<Relationship Id="rId${i+1}" Type="$_rel/worksheet" Target="worksheets/sheet${i+1}.xml"/>').join()}'
    '<Relationship Id="rIdStyles" Type="$_rel/styles" Target="styles.xml"/></Relationships>');
  file('xl/styles.xml',_styles);
  for(var i=0;i<sheets.length;i++){file('xl/worksheets/sheet${i+1}.xml',sheets[i]);}
  return ZipEncoder().encodeBytes(archive);
}
