import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/utils/smart_timetable_file.dart';
import 'package:qr_attendly/utils/timetable_document.dart';

const _term='2026-08-24';
const _periods='1=07:00-07:50\n2=07:50-08:40\n3=09:00-09:50';
const _text='1 261105000001 - Môn học mẫu ThS.Giảng viên mẫu 2 '
  'Thứ Hai 1 (07g00)->2 (08g40) A4.26 31/08/2026->26/10/2026 '
  '31/08/2026->26/10/2026 Trường mẫu '
  'Thứ Năm 3 (09g00)->3 (09g50) A4.27 03/09/2026->03/09/2026';
List<DocumentTimetableRow> parse(String text,{String filter='',String section=''})=>
  parseReviewedDocumentTimetable(text:text,termStart:_term,termWeeks:19,periodMap:_periods,
    lecturerFilter:filter,sectionFilter:section);
Map<String,Object> line(String text,int left,int top)=>{'text':text,'left':left,'top':top,'right':left+25,'bottom':top+15};

void main(){
  test('OCR bounding boxes are grouped by page and visual row',(){
    expect(reviewableDocumentText([[line('Phòng',80,9),line('Thứ',1,10),line('A101',80,40),line('Hai',1,40)]]),
      'Thứ\tPhòng\nHai\tA101');
    expect(()=>reviewableDocumentText([[]]),throwsFormatException);
    expect(()=>reviewableDocumentText([[{'text':'Invalid','left':3,'top':1,'right':2,'bottom':5}]]),throwsFormatException);
  });
  test('explicit dates and single-period rows are preserved',(){
    final rows=parse(_text);
    expect(rows.length,2);
    expect(rows.first.firstDate,DateTime.utc(2026,8,31));
    expect(rows.first.repeats,9);
    expect(rows.first.lecturerName,'ThS.Giảng viên mẫu');
    expect(rows.last.repeats,1);
    expect(rows.last.startTime,'09:00');
    expect(rows.last.endTime,'09:50');
    final csv=reviewedDocumentToSmartCsv(rows:rows,schoolName:'Trường mẫu',academicYear:'2026-2027',semester:'1',termStart:_term,termWeeks:19);
    expect(csv,contains('"2026-08-31","07:00","08:40","A4.26","9","1"'));
  });
  test('missing or inconsistent dates, wrong hours and unscheduled course fail',(){
    expect(()=>parse(_text.replaceFirst('31/08/2026->26/10/2026 31/08/2026->26/10/2026','')),throwsFormatException);
    expect(()=>parse(_text.replaceFirst('31/08/2026->26/10/2026','31/08/2026->19/10/2026')),throwsFormatException);
    expect(()=>parse(_text.replaceAll('31/08/2026','01/09/2026')),throwsFormatException);
    expect(()=>parse(_text.replaceFirst('08g40','08g50')),throwsFormatException);
    expect(()=>parse(_text+' 261105000002 - Chưa có lịch'),throwsFormatException);
    expect(()=>parse(_text.replaceAll('31/08/2026','31/02/2026')),throwsFormatException);
  });
  test('explicit alternating weeks only',(){
    final rows=parse(_text.replaceFirst('31/08/2026->26/10/2026 31/08/2026->26/10/2026','2-8 chẵn'));
    expect(rows.first.repeats,4);
    expect(rows.first.interval,2);
  });
  test('lecturer filter and section are exact',(){
    final text=_text+' 2 261105000002 - Môn khác TS.Giảng viên khác 3 '
      'Thứ Hai 3 (09g00)->3 (09g50) A4.30 31/08/2026->31/08/2026';
    expect(()=>parse(text),throwsFormatException);
    expect(parse(text,filter:'TS.Giảng viên khác').single.courseCode,'261105000002');
    expect(parse(text,section:'261105000001').length,2);
  });
  test('official import requires one section, explicit roster, bounded weeks',(){
    String official(List<String> students,int to)=>reviewedDocumentToOfficialCsv(rows:parse(_text),
      academicYear:'2026-2027',semester:'1',termStart:_term,termWeeks:19,lecturerUid:'teacher-demo',
      studentUids:students,fromWeek:2,toWeek:to);
    final csv=official(['student-demo'],2);
    expect(csv.split('\n').length,3);
    expect(csv,contains('"HK1"'));
    expect(csv,contains('2026-08-31T07:00:00+07:00'));
    expect(()=>official([],2),throwsFormatException);
    expect(()=>official(['student-demo','student-demo'],2),throwsFormatException);
    expect(()=>official(List.generate(120,(i)=>'s-$i'),10),throwsFormatException);
  });
}
