import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/services/ScheduleService.dart';

void main() {
  group('Timetable', () {
    test('maps periods to school times and sessions', () {
      expect(Timetable.startOf(1), '07:00');
      expect(Timetable.endOf(2), '08:40');
      expect(Timetable.startOf(3), '09:00');
      expect(Timetable.endOf(5), '11:30');
      expect(Timetable.startOf(6), '13:00');
      expect(Timetable.endOf(9), '16:40');
      expect(Timetable.startOf(10), '18:00');
      expect(Timetable.sessionOf(1), 'morning');
      expect(Timetable.sessionOf(5), 'morning');
      expect(Timetable.sessionOf(6), 'afternoon');
      expect(Timetable.sessionOf(9), 'afternoon');
      expect(Timetable.sessionOf(10), 'evening');
      expect(Timetable.weekdays, [2, 3, 4, 5, 6, 7, 8]);
    });

    test('computes semester week numbers and dates', () {
      expect(Timetable.weekNumberFor(DateTime(2026, 8, 24)), 1);
      expect(Timetable.weekNumberFor(DateTime(2026, 12, 23)), 18);
      expect(Timetable.weekStartDate(18), DateTime(2026, 12, 21));
      final dates = Timetable.datesOfWeek(18);
      expect(dates[2], DateTime(2026, 12, 21));
      expect(dates[8], DateTime(2026, 12, 27));
    });
  });

  group('ScheduleSession', () {
    ScheduleSession build({
      String id = '1',
      String maLop = 'CNTT46D',
      String phong = 'A4.26',
      String gv = 'ThS.Võ Thị Mỹ',
      int thu = 5,
      int start = 3,
      int end = 5,
    }) {
      return ScheduleSession(
        id: id,
        maLHP: '261105032805',
        tenMon: 'Kiến trúc hướng dịch vụ',
        maLop: maLop,
        thu: thu,
        tietBatDau: start,
        tietKetThuc: end,
        phongHoc: phong,
        giangVien: gv,
      );
    }

    test('parses and derives labels', () {
      final s = build();
      expect(s.tietLabel, 'Tiết 3–5');
      expect(s.thoiGianLabel, '09:00 – 11:30');
      expect(s.buoi, 'morning');
      expect(s.thuLabel, 'Thứ 5');
      expect(s.normalizedGiangVien, 'võ thị mỹ');
    });

    test('supports Sunday and evening sessions', () {
      final s = build(thu: 8, start: 10, end: 12);
      expect(s.thuLabel, 'Chủ nhật');
      expect(s.buoi, 'evening');
      expect(s.thoiGianLabel, '18:00 – 20:30');
    });

    test('filters by class, room and lecturer', () {
      final sessions = [
        build(id: 'a', maLop: 'CNTT46D', phong: 'A4.26', gv: 'ThS.Võ Thị Mỹ'),
        build(id: 'b', maLop: 'CNTT47A', phong: 'A5.05', gv: 'TS.Nguyễn Thanh Bình'),
      ];

      expect(
        ScheduleService.filterByClass(sessions, 'CNTT46D').map((e) => e.id),
        ['a'],
      );
      expect(
        ScheduleService.filterByRoom(sessions, 'A5.05').map((e) => e.id),
        ['b'],
      );
      expect(
        ScheduleService.filterByLecturer(
          sessions,
          lectureId: '',
          name: 'Võ Thị Mỹ',
        ).map((e) => e.id),
        ['a'],
      );
      expect(
        ScheduleService.filterByLecturer(
          sessions,
          lectureId: '',
          name: 'Nguyễn Thanh Bình',
        ).map((e) => e.id),
        ['b'],
      );
    });

    test('filters sessions by teaching week range and parity', () {
      final all = build();
      expect(all.isActiveInWeek(1), true);
      expect(all.isActiveInWeek(19), true);

      final odd = ScheduleSession(
        id: 'odd',
        maLHP: 'x',
        tenMon: 'x',
        maLop: 'CNTT46D',
        thu: 2,
        tietBatDau: 1,
        tietKetThuc: 2,
        phongHoc: 'A1',
        giangVien: 'gv',
        tuanBatDau: 1,
        tuanKetThuc: 19,
        tuanChanLe: 'odd',
      );
      expect(odd.isActiveInWeek(1), true);
      expect(odd.isActiveInWeek(2), false);

      final even = ScheduleSession(
        id: 'even',
        maLHP: 'x',
        tenMon: 'x',
        maLop: 'CNTT46D',
        thu: 2,
        tietBatDau: 1,
        tietKetThuc: 2,
        phongHoc: 'A1',
        giangVien: 'gv',
        tuanBatDau: 5,
        tuanKetThuc: 10,
        tuanChanLe: 'even',
      );
      expect(even.isActiveInWeek(4), false);
      expect(even.isActiveInWeek(6), true);
      expect(even.isActiveInWeek(7), false);
      expect(even.isActiveInWeek(10), true);
      expect(even.isActiveInWeek(11), false);
    });

    test('sorts by weekday then start period', () {
      final list = [
        build(id: 'sun', thu: 8, start: 1),
        build(id: 'mon-late', thu: 2, start: 6),
        build(id: 'mon-early', thu: 2, start: 1),
      ]..sort(ScheduleSession.compare);
      expect(list.map((e) => e.id), ['mon-early', 'mon-late', 'sun']);
    });
  });
}
