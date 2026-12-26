import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/utils/schedule_import_parser.dart';

void main() {
  group('ScheduleImportParser', () {
    test('parses CSV with header', () {
      const csv =
          'maLHP,tenMon,giangVien,stc,maLop,thu,tietBatDau,tietKetThuc,phongHoc,tuanBatDau,tuanKetThuc,tuanChanLe\n'
          '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,2,1,2,4T.11.1,1,19,all\n'
          '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,5,3,5,A4.26,1,19,all';

      final result = ScheduleImportParser.parse(csv);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 2);

      final first = result.sessions.first;
      expect(first.maLHP, '261105032805');
      expect(first.tenMon, 'Kiến trúc hướng dịch vụ');
      expect(first.thu, 2);
      expect(first.tietBatDau, 1);
      expect(first.tietKetThuc, 2);
      expect(first.thoiGianLabel, '07:00 – 08:40');
      expect(first.phongHoc, '4T.11.1');
      expect(first.maLop, 'CNTT46D');
      expect(first.stc, 2);
      expect(first.isActiveInWeek(1), true);
    });

    test('parses TSV copy-pasted from Excel without header', () {
      const tsv =
          '261105030505\tThiết kế phần mềm\tTS.Phạm Văn Việt\t4\tCNTT46D\t4\t1\t2\tA7.310\t1\t19\tall';

      final result = ScheduleImportParser.parse(tsv);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 1);
      final s = result.sessions.single;
      expect(s.tenMon, 'Thiết kế phần mềm');
      expect(s.thu, 4);
      expect(s.tietLabel, 'Tiết 1–2');
      expect(s.phongHoc, 'A7.310');
    });

    test('parses HTML table copied from the portal with merged cells', () {
      const html = '''
<table>
  <tr>
    <th>STT</th><th>Mã LHP/Tên LHP</th><th>Tên GV</th><th>STC</th>
    <th>Mã lớp</th><th>Thứ</th><th>Tiết</th><th>Phòng học</th><th>Từ tuần</th>
  </tr>
  <tr>
    <td>1</td><td>261105032805- Kiến trúc hướng dịch vụ</td>
    <td>ThS.Võ Thị Mỹ</td><td>2</td><td>CNTT46D</td>
    <td>Thứ Hai</td><td>1 (07g00) -&gt;2 (08g40)</td><td>4T.11.1</td><td>1-19</td>
  </tr>
  <tr>
    <td></td><td></td><td></td><td></td><td></td>
    <td>Thứ Năm</td><td>3 (09g00) -&gt;5 (11g30)</td><td>A4.26</td><td></td>
  </tr>
  <tr>
    <td></td><td></td><td></td><td></td><td></td>
    <td>Chủ Nhật</td><td>8 (15g00) -&gt;9 (16g40)</td><td>A2.105</td><td></td>
  </tr>
</table>
''';

      final result = ScheduleImportParser.parse(html);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 3);

      final second = result.sessions[1];
      expect(second.maLHP, '261105032805');
      expect(second.tenMon, 'Kiến trúc hướng dịch vụ');
      expect(second.giangVien, 'ThS.Võ Thị Mỹ');
      expect(second.maLop, 'CNTT46D');
      expect(second.stc, 2);
      expect(second.thu, 5);
      expect(second.tietBatDau, 3);
      expect(second.tietKetThuc, 5);
      expect(second.phongHoc, 'A4.26');

      final third = result.sessions[2];
      expect(third.thu, 8);
      expect(third.tietBatDau, 8);
      expect(third.tietKetThuc, 9);
    });

    test('reports invalid rows instead of importing them', () {
      const csv =
          'maLHP,tenMon,giangVien,stc,maLop,thu,tietBatDau,tietKetThuc,phongHoc\n'
          '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,9,1,2,A1\n'
          '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,2,5,3,A1\n'
          '261105030505,Thiết kế phần mềm,TS.Phạm Văn Việt,4,CNTT46D,4,1,2,A7.310';

      final result = ScheduleImportParser.parse(csv);
      expect(result.sessions.length, 1);
      expect(result.errors.length, 2);
    });

    test('parses plain text copied from the printed timetable page / PDF', () {
      // Fragmented exactly like copying the print page or a PDF: cells broken
      // across lines, merged course cells printed only once, page footer noise.
      const printed = '''
11:01 23/12/26                        Thời khóa biểu
THỜI KHÓA BIỂU SINH VIÊN
STT   Mã LHP/ Tên
LHP   Tên GV   STC   Mã lớp   Thứ   Tiết(giờ
bắt đầu)   Phòng
học   Tuần
1   261105032805-
Kiến trúc
hướng dịch vụ   ThS.Võ Thị
Mỹ   2   CNTT46D
(Công
nghệ
thông tin
46D)   Thứ
Hai   1
(07g00)-
>2
(08g40)   4T.11.1   1
-
19
Thứ
Năm   3
(09g00)-
>5
(11g30)   A4.26
Thứ
Năm   6
(13g00)-
>7
(14g40)   4T.11.1
2   261105016505-
Phát triển phần
mềm hướng
đối tượng   TS.Nguyễn
Thanh
Bình   3   CNTT46D
(Công
nghệ
thông tin
46D)   Thứ
Hai   3
(09g00)-
>5
(11g30)   A4.49
Chủ
Nhật   8
(15g00)-
>9
(16g40)   A2.105
https://daotao.qnu.edu.vn/student/schedules                1/2
''';

      final result = ScheduleImportParser.parse(printed);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 5);

      final first = result.sessions[0];
      expect(first.maLHP, '261105032805');
      expect(first.tenMon, 'Kiến trúc hướng dịch vụ');
      expect(first.giangVien, 'ThS.Võ Thị Mỹ');
      expect(first.stc, 2);
      expect(first.maLop, 'CNTT46D');
      expect(first.thu, 2);
      expect(first.tietBatDau, 1);
      expect(first.tietKetThuc, 2);
      expect(first.phongHoc, '4T.11.1');
      expect(first.tuanBatDau, 1);
      expect(first.tuanKetThuc, 19);

      final second = result.sessions[1];
      expect(second.tenMon, 'Kiến trúc hướng dịch vụ');
      expect(second.thu, 5);
      expect(second.tietBatDau, 3);
      expect(second.tietKetThuc, 5);
      expect(second.phongHoc, 'A4.26');

      final fourth = result.sessions[3];
      expect(fourth.maLHP, '261105016505');
      expect(fourth.tenMon, 'Phát triển phần mềm hướng đối tượng');
      expect(fourth.giangVien, 'TS.Nguyễn Thanh Bình');
      expect(fourth.stc, 3);
      expect(fourth.thu, 2);
      expect(fourth.tietBatDau, 3);
      expect(fourth.tietKetThuc, 5);
      expect(fourth.phongHoc, 'A4.49');

      final fifth = result.sessions[4];
      expect(fifth.tenMon, 'Phát triển phần mềm hướng đối tượng');
      expect(fifth.thu, 8);
      expect(fifth.tietBatDau, 8);
      expect(fifth.tietKetThuc, 9);
      expect(fifth.phongHoc, 'A2.105');
    });

    test('parses TSV copied from the print page with empty merged cells', () {
      const tsv =
          'STT\tMã LHP/ Tên LHP\tTên GV\tSTC\tMã lớp\tThứ\tTiết(giờ bắt đầu)\tPhòng học\tTuần\n'
          '1\t261105032805- Kiến trúc hướng dịch vụ\tThS.Võ Thị Mỹ\t2\tCNTT46D\tThứ Hai\t1 (07g00)->2 (08g40)\t4T.11.1\t1-19\n'
          '\t\t\t\t\tThứ Năm\t3 (09g00)->5 (11g30)\tA4.26\t';

      final result = ScheduleImportParser.parse(tsv);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 2);
      expect(result.sessions[1].tenMon, 'Kiến trúc hướng dịch vụ');
      expect(result.sessions[1].thu, 5);
      expect(result.sessions[1].tietBatDau, 3);
      expect(result.sessions[1].tietKetThuc, 5);
      expect(result.sessions[1].phongHoc, 'A4.26');
    });

    test('carries merged cells forward in delimited rows', () {
      const tsv =
          'maLHP\ttenMon\tgiangVien\tstc\tmaLop\tthu\ttietBatDau\ttietKetThuc\tphongHoc\ttuan\n'
          '261105032805\tKiến trúc hướng dịch vụ\tThS.Võ Thị Mỹ\t2\tCNTT46D\t2\t1\t2\t4T.11.1\t1-19\n'
          '\t\t\t\t\t5\t3\t5\tA4.26\t';

      final result = ScheduleImportParser.parse(tsv);
      expect(result.errors, isEmpty);
      expect(result.sessions.length, 2);
      expect(result.sessions[1].maLHP, '261105032805');
      expect(result.sessions[1].tenMon, 'Kiến trúc hướng dịch vụ');
      expect(result.sessions[1].thu, 5);
      expect(result.sessions[1].tietBatDau, 3);
      expect(result.sessions[1].tietKetThuc, 5);
      expect(result.sessions[1].phongHoc, 'A4.26');
    });

    test('deduplicates generated ids for identical rows', () {
      const csv =
          'maLHP,tenMon,giangVien,stc,maLop,thu,tietBatDau,tietKetThuc,phongHoc\n'
          '261105030505,Thiết kế phần mềm,TS.Phạm Văn Việt,4,CNTT46D,4,1,2,A7.310\n'
          '261105030505,Thiết kế phần mềm,TS.Phạm Văn Việt,4,CNTT46D,4,1,2,A7.310';

      final result = ScheduleImportParser.parse(csv);
      expect(result.sessions.length, 2);
      expect(result.sessions[0].id, isNot(result.sessions[1].id));
    });
  });
}
