import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/services/SemesterService.dart';

ScheduleSession _session({
  String id = 'cntt46d_261105032805_2_1_2',
  String hocKy = 'HK1',
  String namHoc = '2026-2027',
  String maLop = 'CNTT46D',
  String maLHP = '261105032805',
}) {
  return ScheduleSession(
    id: id,
    maLHP: maLHP,
    tenMon: 'Kiến trúc hướng dịch vụ',
    maLop: maLop,
    thu: 2,
    tietBatDau: 1,
    tietKetThuc: 2,
    phongHoc: '4T.11.1',
    giangVien: 'ThS.Võ Thị Mỹ',
    hocKy: hocKy,
    namHoc: namHoc,
  );
}

void main() {
  final hk2 = SemesterConfig(
    hocKy: 'HK2',
    namHoc: '2026-2027',
    startDate: DateTime(2027, 1, 11),
    totalWeeks: 18,
  );
  final hk3 = SemesterConfig(
    hocKy: 'HK3',
    namHoc: '2026-2027',
    startDate: DateTime(2027, 6, 7),
    totalWeeks: 8,
  );

  group('SemesterConfig', () {
    test('fallback keeps the original HK1 2026-2027 values', () {
      final f = SemesterConfig.fallback;
      expect(f.label, 'HK1 · 2026-2027');
      expect(f.usesLegacyIds, isTrue);
      expect(f.weekNumberFor(DateTime(2026, 8, 24)), 1);
      expect(f.weekStartDate(18), DateTime(2026, 12, 21));
      expect(f.datesOfWeek(18)[8], DateTime(2026, 12, 27));
    });

    test('computes weeks for a custom semester', () {
      expect(hk2.weekNumberFor(DateTime(2027, 1, 11)), 1);
      expect(hk2.weekNumberFor(DateTime(2027, 1, 17)), 1);
      expect(hk2.weekNumberFor(DateTime(2027, 1, 18)), 2);
      expect(hk2.weekNumberFor(DateTime(2027, 5, 20)), 18);
      // Dates after the last week clamp to the last week.
      expect(hk2.weekNumberFor(DateTime(2027, 8, 1)), 18);
      // Dates before week 1 clamp to week 1.
      expect(hk2.weekNumberFor(DateTime(2026, 12, 1)), 1);
      expect(hk2.weekStartDate(3), DateTime(2027, 1, 25));
      expect(hk2.datesOfWeek(1)[2], DateTime(2027, 1, 11));
      expect(hk2.datesOfWeek(1)[8], DateTime(2027, 1, 17));
      expect(hk2.startDateLabel, '11/01/2027');
    });

    test('serialises and deserialises through Firestore maps', () {
      final map = hk2.toMap();
      expect(map['hocKy'], 'HK2');
      expect(map['namHoc'], '2026-2027');
      expect(map['startDate'], '2027-01-11');
      expect(map['totalWeeks'], 18);

      final parsed = SemesterConfig.fromMap(map);
      expect(parsed.hocKy, hk2.hocKy);
      expect(parsed.namHoc, hk2.namHoc);
      expect(parsed.startDate, hk2.startDate);
      expect(parsed.totalWeeks, 18);
    });

    test('falls back on missing or invalid fields and clamps weeks', () {
      final empty = SemesterConfig.fromMap(const {});
      expect(empty.hocKy, 'HK1');
      expect(empty.namHoc, '2026-2027');
      expect(empty.startDate, DateTime(2026, 8, 24));
      expect(empty.totalWeeks, 19);

      final clamped = SemesterConfig.fromMap({
        'hocKy': 'HK2',
        'namHoc': '2027-2028',
        'startDate': '2028-01-10',
        'totalWeeks': 99,
      });
      expect(clamped.totalWeeks, 30);
      expect(clamped.startDate, DateTime(2028, 1, 10));

      final badDate = SemesterConfig.fromMap({
        'hocKy': 'HK2',
        'namHoc': '2027-2028',
        'startDate': 'not-a-date',
        'totalWeeks': 0,
      });
      expect(badDate.startDate, DateTime(2026, 8, 24));
      expect(badDate.totalWeeks, 1);
    });

    test('namespaces document ids per semester', () {
      expect(SemesterConfig.fallback.usesLegacyIds, isTrue);
      expect(hk2.usesLegacyIds, isFalse);
      expect(hk2.slug, 'hk2_20262027');
      expect(hk2.docIdFor('cntt46d_1_2_3'), 'hk2_20262027_cntt46d_1_2_3');
      expect(SemesterConfig.fallback.docIdFor('cntt46d_1_2_3'), 'cntt46d_1_2_3');
      expect(
        hk2.baseIdOf('hk2_20262027_cntt46d_1_2_3'),
        'cntt46d_1_2_3',
      );
      expect(hk2.baseIdOf('cntt46d_1_2_3'), 'cntt46d_1_2_3');
    });
  });

  group('Reusing a timetable for the next semester', () {
    test('forSemester renames hocKy/namHoc and prefixes the id', () {
      final source = _session();
      final moved = source.forSemester(hk2);

      expect(moved.id, 'hk2_20262027_cntt46d_261105032805_2_1_2');
      expect(moved.hocKy, 'HK2');
      expect(moved.namHoc, '2026-2027');
      expect(moved.maLHP, source.maLHP);
      expect(moved.tenMon, source.tenMon);
      expect(moved.maLop, source.maLop);
      expect(moved.thu, source.thu);
      expect(moved.tietBatDau, source.tietBatDau);
      expect(moved.tietKetThuc, source.tietKetThuc);
      expect(moved.phongHoc, source.phongHoc);
      expect(moved.giangVien, source.giangVien);
    });

    test('reusing twice does not stack semester prefixes', () {
      final moved = _session().forSemester(hk2);
      final movedAgain = moved.forSemester(hk3);
      expect(movedAgain.id, 'hk3_20262027_cntt46d_261105032805_2_1_2');
      expect(movedAgain.hocKy, 'HK3');
    });

    test('moving back to the original semester restores legacy ids', () {
      final moved = _session().forSemester(hk2);
      final back = moved.forSemester(SemesterConfig.fallback);
      expect(back.id, 'cntt46d_261105032805_2_1_2');
      expect(back.hocKy, 'HK1');
    });
  });

  group('SemesterService helpers', () {
    test('lists distinct semesters oldest to newest and counts sessions', () {
      final sessions = [
        _session(id: 'a', hocKy: 'HK1', namHoc: '2026-2027'),
        _session(id: 'b', hocKy: 'HK1', namHoc: '2026-2027'),
        _session(id: 'c', hocKy: 'HK2', namHoc: '2026-2027'),
        _session(id: 'd', hocKy: 'HK1', namHoc: '2025-2026'),
      ];
      final semesters = SemesterService.semestersOf(sessions);
      expect(semesters.map((s) => '${s.namHoc}/${s.hocKy}').toList(), [
        '2025-2026/HK1',
        '2026-2027/HK1',
        '2026-2027/HK2',
      ]);
      expect(
        SemesterService.countSessionsOf(sessions, SemesterConfig.fallback),
        2,
      );
      expect(SemesterService.countSessionsOf(sessions, hk2), 1);
      expect(SemesterService.countSessionsOf(sessions, hk3), 0);
    });
  });
}
