import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:qr_attendly/utils/schedule_import_parser.dart';

const smartHeader=['schoolName','academicYear','semester','courseCode','sectionCode','title','termStart','termWeeks',
  'firstDate','startTime','endTime','room','repeats','interval'];
String smartCsvRow(Iterable<Object?> cells)=>cells.map((v)=>'"'+(v??'').toString().replaceAll('"','""')+'"').join(',');
String _date(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
const _bad=FormatException('Invalid or unsupported timetable file.');

// Preflight central directory before decompression: bounded ZIP, no ZIP64,
// encryption, path traversal, huge entries or extra embedded content.
void _checkZip(Uint8List bytes){
  if(bytes.length>2*1024*1024||bytes.length<22)throw _bad;
  final d=ByteData.sublistView(bytes);
  int u16(int o)=>d.getUint16(o,Endian.little);
  int u32(int o)=>d.getUint32(o,Endian.little);
  var end=-1;
  for(var i=bytes.length-22;i>=0&&i>=bytes.length-65557;i--){
    if(u32(i)==0x06054b50&&i+22+u16(i+20)==bytes.length){end=i;break;}
  }
  if(end<0||u16(end+4)!=0||u16(end+6)!=0||u16(end+8)!=u16(end+10))throw _bad;
  final entries=u16(end+10),size=u32(end+12),offset=u32(end+16);
  if(entries<1||entries>80||offset+size!=end)throw _bad;
  var p=offset,total=0;
  for(var i=0;i<entries;i++){
    if(p+46>end||u32(p)!=0x02014b50||(u16(p+8)&1)!=0)throw _bad;
    final compressed=u32(p+20),uncompressed=u32(p+24),nameLen=u16(p+28),extra=u16(p+30),comment=u16(p+32);
    if(compressed>bytes.length||uncompressed>2*1024*1024||p+46+nameLen+extra+comment>end)throw _bad;
    total+=uncompressed;
    if(total>4*1024*1024)throw _bad;
    final name=utf8.decode(bytes.sublist(p+46,p+46+nameLen));
    if(name.startsWith('/')||name.contains('\\')||name.split('/').contains('..'))throw _bad;
    p+=46+nameLen+extra+comment;
  }
  if(p!=end)throw _bad;
}
Iterable<XmlElement> _nodes(XmlNode root,String name)=>root.descendants.whereType<XmlElement>().where((e)=>e.name.local==name);
String _text(XmlNode node,String name)=>_nodes(node,name).map((e)=>e.innerText).join();
String _excelDate(double n,bool date1904){
  if(n!=n.roundToDouble()||n<1||n>80000)throw _bad;
  final d=(date1904?DateTime.utc(1904):DateTime.utc(1899,12,30)).add(Duration(days:n.toInt()));
  if(d.year<2000||d.year>2099)throw _bad;
  return _date(d);
}
String _excelTime(double n){
  final minute=(n*1440).round();
  if(n<0||n>=1||minute>=1440||(n*1440-minute).abs()>.001)throw _bad;
  return '${(minute~/60).toString().padLeft(2,'0')}:${(minute%60).toString().padLeft(2,'0')}';
}
/// Decode only the first visible worksheet. All formulas and unsupported cells
/// are rejected, rather than executed or interpreted using cached results.
String smartXlsxToCsv(Uint8List bytes)=>_templateXlsxToCsv(bytes,smartHeader,smart:true);
String officialTimetableXlsxToCsv(Uint8List bytes)=>_templateXlsxToCsv(bytes,officialTimetableHeader,smart:false);
String _templateXlsxToCsv(Uint8List bytes,List<String> header,{required bool smart}){
  _checkZip(bytes);
  final zip=ZipDecoder().decodeBytes(bytes,verify:true);
  XmlDocument? read(String path,{bool optional=false}){
    final f=zip.findFile(path);
    if(f==null){if(optional)return null;throw _bad;}
    if(f.size>2*1024*1024)throw _bad;
    final text=utf8.decode(f.content);
    if(RegExp(r'<!DOCTYPE|<!ENTITY',caseSensitive:false).hasMatch(text))throw _bad;
    return XmlDocument.parse(text);
  }
  final workbook=read('xl/workbook.xml')!,rels=read('xl/_rels/workbook.xml.rels')!;
  final sheets=_nodes(workbook,'sheet').where((e)=>!['hidden','veryHidden'].contains(e.getAttribute('state'))).toList();
  if(sheets.isEmpty)throw _bad;
  final id=sheets.first.getAttribute('id',namespace:'http://schemas.openxmlformats.org/officeDocument/2006/relationships');
  final rel=_nodes(rels,'Relationship').where((e)=>e.getAttribute('Id')==id).toList();
  if(rel.length!=1||rel.first.getAttribute('TargetMode')=='External')throw _bad;
  final target=rel.first.getAttribute('Target')??'';
  final path=target.startsWith('/')?target.substring(1):'xl/$target';
  if(!RegExp(r'^xl/worksheets/[A-Za-z0-9_-]+\.xml$').hasMatch(path))throw _bad;
  final worksheet=read(path)!;
  final date1904=_nodes(workbook,'workbookPr').any((e)=>['1','true'].contains(e.getAttribute('date1904')));
  final shared=read('xl/sharedStrings.xml',optional:true);
  final strings=shared==null?<String>[]:_nodes(shared,'si').map((e)=>_text(e,'t')).toList();
  if(strings.length>5000)throw _bad;
  final output=<String>[];
  for(final row in _nodes(worksheet,'row')){
    final values=List<String>.filled(header.length,'');
    final used=<int>{};
    for(final cell in row.childElements.where((e)=>e.name.local=='c')){
      final ref=cell.getAttribute('r')??'',match=RegExp(r'^([A-Z]+)[1-9]\d*$').firstMatch(ref);
      if(match==null)throw _bad;
      var index=0;
      for(final code in match.group(1)!.codeUnits){index=index*26+code-64;}
      index--;
      final value=_text(cell,'v'),type=cell.getAttribute('t');
      if(_nodes(cell,'f').isNotEmpty)throw _bad;
      String text;
      if(type=='s'){
        final i=int.tryParse(value);
        if(i==null||i<0||i>=strings.length)throw _bad;
        text=strings[i];
      }else if(type=='inlineStr')text=_text(cell,'t');
      else if(type=='str')text=value;
      else if(type==null||type=='n'){
        text=value;
        if(!smart&&value.isNotEmpty&&output.isNotEmpty&&[5,6].contains(index))throw _bad;
        if(smart&&value.isNotEmpty&&output.isNotEmpty&&[6,8,9,10].contains(index)){
          final n=double.tryParse(value);
          if(n==null||!n.isFinite)throw _bad;
          text=[6,8].contains(index)?_excelDate(n,date1904):_excelTime(n);
        }
      }else if(value.isEmpty)text='';
      else throw _bad;
      if(index<0||index>=values.length){if(text.trim().isNotEmpty)throw _bad;continue;}
      if(!used.add(index))throw _bad;
      values[index]=text;
    }
    if(values.every((v)=>v.trim().isEmpty))continue;
    if(output.isEmpty&&!List.generate(header.length,(i)=>values[i].trim()==header[i]).every((v)=>v))throw _bad;
    output.add(smartCsvRow(values));
    if(output.length>(smart?61:21))throw _bad;
  }
  if(output.length<2)throw _bad;
  final csv=output.join('\n');
  if(utf8.encode(csv).length>128*1024)throw _bad;
  return csv;
}
/// Convert copied PDF/portal text to explicit dates, not an automatic publish.
String printedTimetableToCsv({required String text,required String schoolName,required String academicYear,
  required String semester,required String termStart,required int termWeeks,required String periodMap,
  String lecturerFilter=''}){
  if(utf8.encode(text).length>128*1024||termWeeks<1||termWeeks>24||
    !RegExp(r'^20\d\d-\d\d-\d\d$').hasMatch(termStart))throw _bad;
  final monday=DateTime.tryParse(termStart+'T00:00:00Z');
  if(monday==null||_date(monday)!=termStart||monday.weekday!=DateTime.monday)throw _bad;
  final times=<int,(String,String)>{};
  for(final line in periodMap.trim().split(RegExp(r'[\n;]+'))){
    final m=RegExp(r'^(\d{1,2})\s*=\s*(\d\d:\d\d)\s*-\s*(\d\d:\d\d)$').firstMatch(line.trim());
    if(m==null)throw _bad;
    final key=int.parse(m.group(1)!);
    if(times.containsKey(key))throw _bad;
    times[key]=(m.group(2)!,m.group(3)!);
  }
  final parsed=ScheduleImportParser.parse(text);
  if(parsed.hasErrors||parsed.sessions.isEmpty)throw FormatException(parsed.errors.take(5).join('\n'));
  final names=parsed.sessions.map((s)=>s.giangVien.trim().toLowerCase()).where((s)=>s.isNotEmpty).toSet();
  final filter=lecturerFilter.trim().toLowerCase();
  if(filter.isEmpty&&names.length>1)throw const FormatException('Multiple lecturers found. Enter the exact lecturer name or code.');
  final output=[smartHeader.join(',')];
  for(final s in parsed.sessions){
    if(filter.isNotEmpty&&filter!=s.giangVien.trim().toLowerCase()&&filter!=s.maGV.trim().toLowerCase())continue;
    if(s.tuanBatDau<1||s.tuanKetThuc>termWeeks||s.tuanKetThuc<s.tuanBatDau||s.thu<2||s.thu>8||
      !times.containsKey(s.tietBatDau)||!times.containsKey(s.tietKetThuc)||s.phongHoc.trim().isEmpty)throw _bad;
    var first=s.tuanBatDau;
    final interval=s.tuanChanLe=='all'?1:2;
    if(s.tuanChanLe=='odd'&&first.isEven||s.tuanChanLe=='even'&&first.isOdd)first++;
    if(first>s.tuanKetThuc)continue;
    final count=(s.tuanKetThuc-first)~/interval+1;
    final start=monday.add(Duration(days:(first-1)*7+s.thu-2));
    final section=s.nhom.trim().isEmpty?s.maLHP:'${s.maLHP}:${s.nhom.trim()}';
    output.add(smartCsvRow([schoolName,academicYear,semester,s.maLHP,section,s.tenMon,termStart,termWeeks,
      _date(start),times[s.tietBatDau]!.$1,times[s.tietKetThuc]!.$2,s.phongHoc,count,interval]));
  }
  if(output.length<2||output.length>61)throw _bad;
  return output.join('\n');
}

const officialTimetableHeader=['sessionId','semester','courseCode','title','room','startAt','endAt','lecturerUid','studentUids',
  'academicYear','sectionCode','classCode','groupCode','lecturerName','credits','periodStart','periodEnd','academicWeek'];

class DocumentTimetableRow {
  final String courseCode,sectionCode,title,lecturerName,room,startTime,endTime;
  final DateTime firstDate;
  final int periodStart,periodEnd,repeats,interval;
  const DocumentTimetableRow({required this.courseCode,required this.sectionCode,required this.title,
    required this.lecturerName,required this.room,required this.startTime,required this.endTime,required this.firstDate,
    required this.periodStart,required this.periodEnd,required this.repeats,required this.interval});
}

String _clock(String h,String m){
  final hour=int.parse(h),minute=int.parse(m);
  if(hour>23||minute>59)throw _bad;
  return '${hour.toString().padLeft(2,'0')}:${minute.toString().padLeft(2,'0')}';
}
DateTime _strictDay(String value){
  final m=RegExp(r'^(\d{1,2})\s*/\s*(\d{1,2})\s*/\s*(20\d\d)$').firstMatch(value.trim());
  if(m==null)throw _bad;
  final d=int.parse(m.group(1)!),month=int.parse(m.group(2)!),y=int.parse(m.group(3)!);
  final date=DateTime.utc(y,month,d);
  if(date.day!=d||date.month!=month||date.year!=y)throw _bad;
  return date;
}
DateTime _strictMonday(String value){
  final date=DateTime.tryParse(value+'T00:00:00Z');
  if(date==null||_date(date)!=value||date.weekday!=DateTime.monday)throw _bad;
  return date;
}
const _docDay=r'(?:thứ\s*(?:hai|ba|tư|năm|sáu|bảy|[2-8])|chủ\s*nhật|cn)';
const _arrow=r'(?:-\s*>|->|→|-|–|—|đến)\s*>?';
final _docAnchor=RegExp(
  r'(?:^|\s)('+_docDay+r')\s+(\d{1,2})\s*\(\s*(\d{1,2})\s*[gh:]\s*(\d{2})\s*\)\s*'+_arrow+
  r'\s*(\d{1,2})\s*\(\s*(\d{1,2})\s*[gh:]\s*(\d{2})\s*\)\s+'
  r'((?=[^\s]*\d)(?=[^\s]*[a-z])[a-z0-9][a-z0-9._/-]{0,19})(?=\s|$)',caseSensitive:false);
const _docDate=r'\d{1,2}\s*/\s*\d{1,2}\s*/\s*20\d\d';
final _datePair=RegExp(r'^\s*('+_docDate+r')\s*'+_arrow+r'\s*('+_docDate+r')(?=\s|$)',caseSensitive:false);
final _explicitWeekPair=RegExp(r'^\s*(\d{1,2})\s*[-–—]\s*(\d{1,2})(?:\s*\(?\s*(lẻ|chẵn|odd|even)\s*\)?)?(?=\s|$)',caseSensitive:false);
String _lecturerLabel(String value)=>value.trim().replaceFirst(
  RegExp(r'(?<=\S)\s+[1-9]$'),''); // Printed credit column after a lecturer name.

/// Strict OCR/copy lane: every detected session needs its own explicit date
/// range or week range. The legacy text parser's inferred/default weeks are
/// intentionally never used. A human confirms continuous weekly recurrence.
List<DocumentTimetableRow> parseReviewedDocumentTimetable({required String text,required String termStart,
  required int termWeeks,required String periodMap,String lecturerFilter='',String sectionFilter=''}){
  if(utf8.encode(text).length>128*1024||termWeeks<1||termWeeks>24)throw _bad;
  final monday=_strictMonday(termStart),termEnd=monday.add(Duration(days:termWeeks*7));
  final periods=<int,(String,String)>{};
  for(final line in periodMap.trim().split(RegExp(r'[\n;]+'))){
    final m=RegExp(r'^(\d{1,2})\s*=\s*(\d\d):(\d\d)\s*-\s*(\d\d):(\d\d)$').firstMatch(line.trim());
    if(m==null)throw _bad;
    final key=int.parse(m.group(1)!);
    if(periods.containsKey(key)||key<1||key>48)throw _bad;
    final a=_clock(m.group(2)!,m.group(3)!),b=_clock(m.group(4)!,m.group(5)!);
    if(b.compareTo(a)<=0)throw _bad;
    periods[key]=(a,b);
  }
  final raw=text.replaceAll(RegExp(r'https?://\S+',caseSensitive:false),' ')
    .replaceAll(RegExp(r'\s+'),' ').trim();
  final anchors=_docAnchor.allMatches(raw).toList(),parsed=ScheduleImportParser.parse(raw);
  if(parsed.hasErrors||anchors.isEmpty||anchors.length!=parsed.sessions.length||anchors.length>60)
    throw const FormatException('Không thể khớp toàn bộ các buổi học. Kiểm tra văn bản OCR, phòng và giờ. / Review all recognized rows.');
  if(RegExp(r'\d{8,14}\s*[-–—]').hasMatch(raw.substring(anchors.last.end)))
    throw const FormatException('Có học phần chưa xếp lịch ở cuối tài liệu. / Unscheduled course at end of document.');
  final result=<DocumentTimetableRow>[];
  final filter=lecturerFilter.trim().toLowerCase(),section=sectionFilter.trim();
  final names=parsed.sessions.map((s)=>_lecturerLabel(s.giangVien).toLowerCase()).where((s)=>s.isNotEmpty).toSet();
  if(filter.isEmpty&&section.isEmpty&&names.length>1)
    throw const FormatException('Có nhiều giảng viên; nhập tên chính xác để lọc. / Multiple lecturers: select the exact name.');
  var prev=0;
  for(var i=0;i<anchors.length;i++){
    final row=anchors[i],session=parsed.sessions[i];
    final prefix=raw.substring(prev,row.start);
    prev=row.end;
    final courseCodes=RegExp(r'\d{8,14}\s*[-–—]').allMatches(prefix);
    if(courseCodes.length>1)throw FormatException('Buổi ${i+1}: có học phần chưa có lịch. Tách hàng chưa xếp lịch trước khi nhập. / Unscheduled or ambiguous course.');
    final p1=int.parse(row.group(2)!),p2=int.parse(row.group(5)!);
    final start=_clock(row.group(3)!,row.group(4)!),end=_clock(row.group(6)!,row.group(7)!);
    final startPeriod=periods[p1],endPeriod=periods[p2];
    if(p1!=session.tietBatDau||p2!=session.tietKetThuc||p2<p1||
      session.phongHoc.toLowerCase()!=row.group(8)!.toLowerCase()||
      startPeriod==null||endPeriod==null||startPeriod.$1!=start||endPeriod.$2!=end||end.compareTo(start)<=0)
      throw FormatException('Buổi ${i+1}: giờ/tiết không khớp bảng giờ đã xác nhận; sửa trước khi nhập. / Period time mismatch.');
    final tail=raw.substring(row.end,i+1<anchors.length?anchors[i+1].start:raw.length);
    final range=_datePair.firstMatch(tail);
    DateTime first,last;int step=1;
    if(range!=null){
      first=_strictDay(range.group(1)!);last=_strictDay(range.group(2)!);
      final repeated=_datePair.firstMatch(tail.substring(range.end));
      if(repeated!=null&&(_strictDay(repeated.group(1)!)!=first||_strictDay(repeated.group(2)!)!=last))
        throw FormatException('Buổi ${i+1}: hai cột ngày không thống nhất. / Conflicting date ranges.');
    }else{
      final weeks=_explicitWeekPair.firstMatch(tail);
      if(weeks==null)throw FormatException('Buổi ${i+1}: thiếu khoảng ngày hoặc tuần rõ ràng; không tự đoán lịch. / Missing explicit dates or weeks.');
      var startWeek=int.parse(weeks.group(1)!);var endWeek=int.parse(weeks.group(2)!);
      final parity=(weeks.group(3)??'').toLowerCase();
      if(startWeek<1||endWeek>termWeeks||endWeek<startWeek)throw _bad;
      if(['lẻ','odd','chẵn','even'].contains(parity)){
        step=2;final odd=['lẻ','odd'].contains(parity);
        if(startWeek.isOdd!=odd)startWeek++;
        if(endWeek.isOdd!=odd)endWeek--;
        if(startWeek>endWeek)throw _bad;
      }
      first=monday.add(Duration(days:(startWeek-1)*7+session.thu-2));
      last=monday.add(Duration(days:(endWeek-1)*7+session.thu-2));
    }
    if(first.isBefore(monday)||!last.isBefore(termEnd)||last.isBefore(first)||
      first.weekday!=session.thu-1||last.weekday!=session.thu-1||last.difference(first).inDays%(7*step)!=0)
      throw FormatException('Buổi ${i+1}: ngày không khớp thứ hoặc nằm ngoài học kỳ. / Dates outside term or wrong weekday.');
    if(range==null){
      final weekMatch=_explicitWeekPair.firstMatch(tail)!;
      final explicitDates=_datePair.firstMatch(tail.substring(weekMatch.end));
      if(explicitDates!=null&&(_strictDay(explicitDates.group(1)!)!=first||_strictDay(explicitDates.group(2)!)!=last))
        throw FormatException('Buổi ${i+1}: khoảng tuần và ngày không khớp. / Conflicting weeks and dates.');
    }
    final sectionCode=session.nhom.trim().isEmpty?session.maLHP:'${session.maLHP}:${session.nhom.trim()}';
    final lecturer=_lecturerLabel(session.giangVien);
    if(section.isNotEmpty&&section!=sectionCode)continue;
    if(filter.isNotEmpty&&filter!=lecturer.toLowerCase()&&filter!=session.maGV.trim().toLowerCase())continue;
    if(lecturer.isEmpty)throw const FormatException('Thiếu tên giảng viên nhận dạng được. / Lecturer name missing.');
    result.add(DocumentTimetableRow(courseCode:session.maLHP,sectionCode:sectionCode,title:session.tenMon,
      lecturerName:lecturer,room:session.phongHoc,startTime:start,endTime:end,firstDate:first,
      periodStart:p1,periodEnd:p2,repeats:last.difference(first).inDays~/(7*step)+1,interval:step));
  }
  if(result.isEmpty)throw const FormatException('Không có buổi học phù hợp bộ lọc. / No matching lessons.');
  return result;
}

String reviewedDocumentToSmartCsv({required List<DocumentTimetableRow> rows,required String schoolName,
  required String academicYear,required String semester,required String termStart,required int termWeeks}){
  return [smartHeader.join(','),for(final s in rows)
    smartCsvRow([schoolName,academicYear,semester,s.courseCode,s.sectionCode,s.title,termStart,termWeeks,
      _date(s.firstDate),s.startTime,s.endTime,s.room,s.repeats,s.interval])].join('\n');
}

/// Official schedules must map exactly ONE section to an explicitly confirmed
/// roster. Users choose a date batch rather than silently truncating occurrences.
/// The authoritative existing backend validates each UID and detects conflicts.
String reviewedDocumentToOfficialCsv({required List<DocumentTimetableRow> rows,required String academicYear,
  required String semester,required String termStart,required int termWeeks,required String lecturerUid,
  required List<String> studentUids,required int fromWeek,required int toWeek}){
  final uid=RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  if(rows.isEmpty||rows.map((r)=>r.sectionCode).toSet().length!=1||rows.map((r)=>r.lecturerName).toSet().length!=1||
    !uid.hasMatch(lecturerUid)||studentUids.isEmpty||studentUids.length>120||
    studentUids.any((s)=>!uid.hasMatch(s)||s==lecturerUid)||studentUids.toSet().length!=studentUids.length||
    fromWeek<1||toWeek<fromWeek||toWeek>termWeeks)throw const FormatException('Chọn đúng một lớp học phần và danh sách UID hợp lệ. / Explicit section and roster required.');
  final monday=_strictMonday(termStart),out=<String>[officialTimetableHeader.join(',')],ids=<String>{};
  for(final s in rows){
    if(!RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(s.courseCode))throw _bad;
    for(var i=0;i<s.repeats;i++){
      final d=s.firstDate.add(Duration(days:i*7*s.interval)),week=d.difference(monday).inDays~/7+1;
      if(week<fromWeek||week>toWeek)continue;
      final date=_date(d),id='doc-${s.courseCode}-${date.replaceAll('-','')}-${s.startTime.replaceAll(':','')}';
      if(!ids.add(id))throw _bad;
      out.add(smartCsvRow([id,'HK$semester',s.courseCode,s.title,s.room,'${date}T${s.startTime}:00+07:00',
        '${date}T${s.endTime}:00+07:00',lecturerUid,studentUids.join('|'),academicYear,s.sectionCode,'','',
        s.lecturerName,'',s.periodStart,s.periodEnd,week]));
    }
  }
  final count=out.length-1;
  if(count<1||count>20||1+count*(2+studentUids.length)>400)
    throw const FormatException('Chia khoảng tuần nhỏ hơn: tối đa 20 buổi và 400 lượt ghi cho mỗi lần nhập. / Select a smaller week batch.');
  return out.join('\n');
}
