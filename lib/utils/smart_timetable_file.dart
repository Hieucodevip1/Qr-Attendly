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
String smartXlsxToCsv(Uint8List bytes){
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
    final values=List<String>.filled(smartHeader.length,'');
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
        if(value.isNotEmpty&&output.isNotEmpty&&[6,8,9,10].contains(index)){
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
    if(output.isEmpty&&!List.generate(smartHeader.length,(i)=>values[i].trim()==smartHeader[i]).every((v)=>v))throw _bad;
    output.add(smartCsvRow(values));
    if(output.length>61)throw _bad;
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
