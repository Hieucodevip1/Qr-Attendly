import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/GenerateQrCodeData.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/LecturerDirectoryService.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/ScheduleService.dart';
import 'package:qr_attendly/services/SemesterService.dart';
import 'package:qr_attendly/utils/session_attendance_window.dart';

ScheduleSession _session({
  String id = 'cntt46a_261105032805_4_1_2',
  String maLop = 'CNTT46A',
  String maLHP = '261105032805',
  String giangVien = 'ThS.Nguyễn Văn An',
  String maGV = '',
  int thu = 4,
  int start = 1,
  int end = 2,
  String hocKy = 'HK1',
  String namHoc = '2026-2027',
  String schoolId = 'qnu',
  String facultyId = 'cntt',
}) {
  return ScheduleSession(
    id: id,
    maLHP: maLHP,
    tenMon: 'Lập trình hướng đối tượng',
    maLop: maLop,
    thu: thu,
    tietBatDau: start,
    tietKetThuc: end,
    phongHoc: 'A4.26',
    giangVien: giangVien,
    maGV: maGV,
    hocKy: hocKy,
    namHoc: namHoc,
    schoolId: schoolId,
    facultyId: facultyId,
  );
}

void main() {
  group('SessionAttendanceWindow', () {
    // Wednesday 23/12/2026, periods 1-2 => 07:00 – 08:40.
    final wednesday = DateTime(2026, 12, 23);
    final session = _session(thu: 4, start: 1, end: 2);

    test('opens 15 minutes early and closes 15 minutes late', () {
      expect(
        SessionAttendanceWindow.opensAt(session, wednesday),
        DateTime(2026, 12, 23, 6, 45),
      );
      expect(
        SessionAttendanceWindow.closesAt(session, wednesday),
        DateTime(2026, 12, 23, 8, 55),
      );
    });

    test('reports the window status on the teaching day', () {
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 23, 6, 44),
        ),
        SessionWindowStatus.notYet,
      );
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 23, 6, 45),
        ),
        SessionWindowStatus.open,
      );
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 23, 8, 0),
        ),
        SessionWindowStatus.open,
      );
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 23, 8, 55),
        ),
        SessionWindowStatus.open,
      );
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 23, 8, 56),
        ),
        SessionWindowStatus.ended,
      );
    });

    test('is only open on the teaching day', () {
      expect(
        SessionAttendanceWindow.status(
          session,
          wednesday,
          DateTime(2026, 12, 24, 7, 30),
        ),
        SessionWindowStatus.wrongDay,
      );
      expect(
        SessionAttendanceWindow.isOpen(
          session,
          wednesday,
          DateTime(2026, 12, 22, 7, 30),
        ),
        isFalse,
      );
    });

    test('finds the session date inside a semester week', () {
      final sem = SemesterConfig.fallback;
      // Week 18 of HK1 2026-2027 is 21/12 – 27/12/2026; thu = 4 is Wednesday.
      final date = SessionAttendanceWindow.dateInWeek(session, sem, 18);
      expect(date, DateTime(2026, 12, 23));
      expect(SessionAttendanceWindow.formatDate(date!), '2026-12-23');
      expect(
        SessionAttendanceWindow.parseDate('2026-12-23'),
        DateTime(2026, 12, 23),
      );
      expect(SessionAttendanceWindow.parseDate('bad'), isNull);
    });
  });

  group('SessionAttendance', () {
    test('builds a doc id and key from session id + date', () {
      expect(
        SessionAttendance.docId('cntt46a_1_2_3', '2026-12-24'),
        'cntt46a_1_2_3_20261224',
      );
      expect(
        SessionAttendance.keyOf('cntt46a_1_2_3', '2026-12-24'),
        'cntt46a_1_2_3|2026-12-24',
      );
      expect(
        SessionAttendance.dateKey(DateTime(2026, 1, 5)),
        '2026-01-05',
      );
    });

    test('parses students and metadata', () {
      final att = SessionAttendance.fromMap('doc1', {
        'sessionId': 's1',
        'date': '2026-12-24',
        'maLop': 'CNTT46A',
        'maLHP': '261105032805',
        'tenMon': 'Lập trình hướng đối tượng',
        'lecturerUid': 'u1',
        'closed': true,
        'students': {
          'st1': {'name': 'Nguyễn Văn A', 'method': 'session_qr', 'distance': 12.5},
        },
      });
      expect(att.sessionId, 's1');
      expect(att.date, '2026-12-24');
      expect(att.maLop, 'CNTT46A');
      expect(att.closed, isTrue);
      expect(att.count, 1);
      expect(att.students['st1']!.name, 'Nguyễn Văn A');
      expect(att.students['st1']!.distance, 12.5);
    });
  });

  group('QRCode payload', () {
    test('keeps session fields for session-linked QR codes', () {
      final qr = QRCode(
        lectureId: 'Ses_s1_123',
        course: 'CNTT46A',
        module: 'Lập trình hướng đối tượng',
        dateCreated: '2026-12-23 07:00:00',
        expirationTime: DateTime(2026, 12, 23, 7, 10),
        secrecyCode: 'secret_1',
        latitude: 13.78,
        longitude: 109.21,
        sessionId: 's1',
        sessionDate: '2026-12-23',
        maLop: 'CNTT46A',
        maLHP: '261105032805',
        schoolId: 'qnu',
      );
      final decoded = QRCode.fromMap(qr.toMap());
      expect(decoded.isSessionAttendance, isTrue);
      expect(decoded.sessionId, 's1');
      expect(decoded.sessionDate, '2026-12-23');
      expect(decoded.maLop, 'CNTT46A');
      expect(decoded.maLHP, '261105032805');
      expect(decoded.schoolId, 'qnu');
      expect(decoded.expirationTime, DateTime(2026, 12, 23, 7, 10));
    });

    test('parses legacy module QR codes without session fields', () {
      final legacy = QRCode.fromMap({
        'lectureId': 'Lec_1',
        'course': 'Computer Science',
        'module': 'Mobile',
        'dateCreated': '2026-12-23 07:00:00',
        'expirationTime': '2026-12-23T07:15:00.000',
        'secrecyCode': 'secret_1',
        'latitude': 13.78,
        'longitude': 109.21,
      });
      expect(legacy.isSessionAttendance, isFalse);
      expect(legacy.sessionId, isNull);
      expect(legacy.course, 'Computer Science');
      expect(legacy.module, 'Mobile');
      expect(legacy.toMap().containsKey('sessionId'), isFalse);
    });
  });

  group('UserScope', () {
    test('normalises roles and derives permissions', () {
      expect(UserScope.normalizeRole('admin'), UserScope.roleAdmin);
      expect(UserScope.normalizeRole('STAFF'), UserScope.roleStaff);
      expect(UserScope.normalizeRole('lecture'), UserScope.roleLecturer);
      expect(UserScope.normalizeRole(null), UserScope.roleStudent);

      const admin = UserScope(role: UserScope.roleAdmin, facultyId: 'cntt');
      expect(admin.isStaff, isTrue);
      expect(admin.isFacultyScoped, isFalse);

      const staff = UserScope(role: UserScope.roleStaff, facultyId: 'cntt');
      expect(staff.isStaff, isTrue);
      expect(staff.isFacultyScoped, isTrue);

      const lecturer = UserScope(role: UserScope.roleLecturer);
      expect(lecturer.isStaff, isFalse);
      expect(lecturer.isLecturer, isTrue);
    });

    test('defaults missing school/faculty fields', () {
      final scope = UserScope.fromMap({'role': 'staff'});
      expect(scope.schoolId, 'qnu');
      expect(scope.facultyId, '');
      expect(scope.role, 'staff');
    });
  });

  group('ScheduleService lecturer matching', () {
    test('matches by lecturer code and ignores name when a code exists', () {
      final sessions = [
        _session(id: 'a', maGV: 'GV001', giangVien: 'ThS.Nguyễn Văn An'),
        _session(id: 'b', maGV: 'GV002', giangVien: 'ThS.Nguyễn Văn An'),
        _session(id: 'c', maGV: '', giangVien: 'ThS.Nguyễn Văn An'),
      ];
      final matched = ScheduleService.filterByLecturer(
        sessions,
        lectureId: 'gv002',
        name: 'Nguyễn Văn An',
      );
      expect(matched.map((s) => s.id), ['b', 'c']);
    });

    test('falls back to normalised name when no code is stored', () {
      final sessions = [
        _session(id: 'a', giangVien: 'ThS. Nguyễn  Văn An'),
        _session(id: 'b', giangVien: 'TS.Trần Thị Bích'),
      ];
      final matched = ScheduleService.filterByLecturer(
        sessions,
        lectureId: 'GV001',
        name: 'Nguyễn Văn An',
      );
      expect(matched.map((s) => s.id), ['a']);
    });
  });

  group('LecturerDirectoryService', () {
    final directory = [
      const LecturerRef(uid: 'u1', name: 'ThS.Nguyễn Văn An', lectureId: 'GV001'),
      const LecturerRef(uid: 'u2', name: 'TS. Trần Thị Bích', lectureId: 'GV002'),
      const LecturerRef(uid: 'u3', name: 'ThS.Võ Thị Mỹ', lectureId: 'GV003'),
      const LecturerRef(uid: 'u4', name: 'ThS.Nguyễn Văn An', lectureId: 'GV004'),
    ];

    test('matches names ignoring academic titles and spacing', () {
      expect(
        LecturerDirectoryService.matchLectureId('TS.Trần Thị Bích', directory),
        'GV002',
      );
      expect(
        LecturerDirectoryService.matchLectureId('Võ Thị Mỹ', directory),
        'GV003',
      );
      expect(
        LecturerDirectoryService.matchLectureId('ThS. Võ Thị Mỹ', directory),
        'GV003',
      );
    });

    test('returns empty for unknown or ambiguous names', () {
      expect(
        LecturerDirectoryService.matchLectureId('Nguyễn Văn An', directory),
        '',
      );
      expect(
        LecturerDirectoryService.matchLectureId('TS.Lê Văn Không Có', directory),
        '',
      );
      expect(LecturerDirectoryService.matchLectureId('', directory), '');
    });

    test('auto-fills maGV only when missing', () {
      final sessions = [
        _session(id: 'a', giangVien: 'TS.Trần Thị Bích', maGV: ''),
        _session(id: 'b', giangVien: 'TS.Trần Thị Bích', maGV: 'GV999'),
        _session(id: 'c', giangVien: 'TS.Lê Văn Không Có', maGV: ''),
      ];
      final filled = LecturerDirectoryService.autoFillMaGV(
        sessions,
        directory,
      );
      expect(filled[0].maGV, 'GV002');
      expect(filled[1].maGV, 'GV999');
      expect(filled[2].maGV, '');
    });
  });

  group('School / faculty scoping', () {
    test('scopeSessions filters by school and faculty', () {
      final sessions = [
        _session(id: 'a', schoolId: 'qnu', facultyId: 'cntt'),
        _session(id: 'b', schoolId: 'qnu', facultyId: 'kt'),
        _session(id: 'c', schoolId: 'qnu', facultyId: ''),
        _session(id: 'd', schoolId: 'hust', facultyId: 'cntt'),
      ];
      expect(
        ScheduleService.scopeSessions(
          sessions,
          schoolId: 'qnu',
          facultyId: '',
        ).map((s) => s.id),
        ['a', 'b', 'c'],
      );
      expect(
        ScheduleService.scopeSessions(
          sessions,
          schoolId: 'qnu',
          facultyId: 'cntt',
        ).map((s) => s.id),
        ['a', 'c'],
      );
      expect(
        ScheduleService.scopeSessions(
          sessions,
          schoolId: 'hust',
          facultyId: '',
        ).map((s) => s.id),
        ['d'],
      );
    });

    test('sessions default to the default school and keep scope on copy', () {
      final legacy = ScheduleSession.fromMap('id', {
        'maLHP': 'x',
        'tenMon': 'x',
        'maLop': 'CNTT46D',
        'thu': 2,
        'tietBatDau': 1,
        'tietKetThuc': 2,
        'phongHoc': 'A1',
        'giangVien': 'gv',
      });
      expect(legacy.schoolId, 'qnu');
      expect(legacy.facultyId, '');

      final scoped = legacy.copyWith(maGV: 'GV001', facultyId: 'cntt');
      expect(scoped.schoolId, 'qnu');
      expect(scoped.facultyId, 'cntt');
      expect(scoped.maGV, 'GV001');

      final next = scoped.forSemester(
        SemesterConfig(
          hocKy: 'HK2',
          namHoc: '2026-2027',
          startDate: DateTime(2027, 1, 11),
        ),
      );
      expect(next.schoolId, 'qnu');
      expect(next.facultyId, 'cntt');
      expect(next.maGV, 'GV001');
      expect(next.toMap()['schoolId'], 'qnu');
      expect(next.toMap()['facultyId'], 'cntt');
    });

    test('semester config documents are scoped per school', () {
      expect(SemesterService.docPathFor('qnu'), 'app_config/timetable');
      expect(SemesterService.docPathFor(''), 'app_config/timetable');
      expect(
        SemesterService.docPathFor('hust'),
        'app_config/hust_timetable',
      );
    });

    test('organisation helpers resolve school scope and faculty names', () {
      expect(OrgService.schoolIdOf({}), UserScope.defaultSchoolId);
      expect(OrgService.schoolIdOf({'schoolId': ''}), UserScope.defaultSchoolId);
      expect(OrgService.schoolIdOf({'schoolId': 'hust'}), 'hust');

      final faculties = [
        const FacultyInfo(id: 'cntt', code: 'CNTT', name: 'Công nghệ thông tin', schoolId: 'qnu', aliases: ['Computer Science']),
        const FacultyInfo(id: 'kinh', code: 'KINH', name: 'Kinh tế', schoolId: 'hust'),
      ];
      expect(
        OrgService.facultyIdForDepartment('Computer Science', faculties),
        'cntt',
      );
      expect(OrgService.facultyNameOf('kinh', faculties), 'Kinh tế');
    });
  });
}
