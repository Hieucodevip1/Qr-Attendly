import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/utils/smart_timetable_file.dart';

Uint8List workbook({bool formula=false}){
  final zip=Archive();
  void add(String path,String xml){
    zip.addFile(ArchiveFile.string(path,xml));
  }
  add('xl/workbook.xml','<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Schedule" r:id="rId1"/></sheets></workbook>');
  add('xl/_rels/workbook.xml.rels','<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>');
  String row(int n,List<String> values)=>'<row r="$n">'+
    List.generate(values.length,(i){
      final ref='${String.fromCharCode(65+i)}$n';
      if(formula&&n==2&&i==9)return '<c r="$ref"><f>1+1</f><v>2</v></c>';
      return '<c r="$ref" t="inlineStr"><is><t>${values[i]}</t></is></c>';
    }).join()+'</row>';
  add('xl/worksheets/sheet1.xml','<worksheet><sheetData>${row(1,smartHeader)}${row(2,['School','2026-2027','2','STAT','A','Statistics','2027-01-04','15','2027-01-07','08:00','10:00','R1','15','1'])}</sheetData></worksheet>');
  return ZipEncoder().encodeBytes(zip);
}
void main(){
  test('XLSX template becomes editable CSV; formula is rejected',(){
    final csv=smartXlsxToCsv(workbook());
    expect(csv,contains('"Statistics"'));
    expect(csv,contains('"2027-01-07"'));
    expect(()=>smartXlsxToCsv(workbook(formula:true)),throwsFormatException);
  });
  test('copied timetable generates explicit dates with confirmed period mapping',(){
    const csv='maLHP,tenMon,giangVien,stc,maLop,thu,tietBatDau,tietKetThuc,phongHoc,tuanBatDau,tuanKetThuc,tuanChanLe\n'
      '261105032805,Statistics,Teacher,2,Class,5,1,2,R1,1,15,all';
    final converted=printedTimetableToCsv(text:csv,schoolName:'School',academicYear:'2026-2027',semester:'2',
      termStart:'2027-01-04',termWeeks:15,periodMap:'1=07:00-07:50\n2=07:50-08:40');
    expect(converted,contains('"2027-01-07","07:00","08:40","R1","15","1"'));
  });
}
