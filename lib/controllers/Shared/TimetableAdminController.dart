import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/ScheduleService.dart';
import 'package:qr_attendly/services/SessionAttendanceService.dart';
import 'package:qr_attendly/utils/session_attendance_window.dart';

enum SessionReportStatus { attended, missing, upcoming }

/// One session of the selected week with its attendance status.
class SessionReportRow {
  final ScheduleSession session;
  final DateTime date;
  final SessionAttendance? attendance;
  final SessionReportStatus status;

  const SessionReportRow({
    required this.session,
    required this.date,
    this.attendance,
    required this.status,
  });

  int get count => attendance?.count ?? 0;
}

/// Staff (giáo vụ / quản trị trường) timetable administration:
/// attendance report of the selected week, full session list and the
/// class → faculty catalogue, all scoped to the staff member's school/faculty.
class TimetableAdminController extends GetxController {
  final SemesterController _semester = Get.find<SemesterController>();

  var scope = Rxn<UserScope>();
  var isLoading = true.obs;
  var selectedTab = 0.obs; // 0 report · 1 sessions · 2 classes
  var selectedWeek = 1.obs;
  var now = DateTime.now().obs;
  var onlyMissing = false.obs;
  var search = ''.obs;
  var notice = ''.obs;
  var savingClass = ''.obs;
  var schoolName = ''.obs;

  var sessions = <ScheduleSession>[].obs;
  var attendanceByKey = <String, SessionAttendance>{}.obs;
  var faculties = <FacultyInfo>[].obs;
  var classes = <ClassInfo>[].obs;

  List<ScheduleSession> _all = [];
  StreamSubscription<List<ScheduleSession>>? _scheduleSub;
  StreamSubscription<List<SessionAttendance>>? _attendanceSub;
  StreamSubscription<List<FacultyInfo>>? _facultySub;
  StreamSubscription<List<ClassInfo>>? _classSub;
  StreamSubscription<List<SchoolInfo>>? _schoolSub;
  Worker? _semesterWorker;
  Timer? _ticker;

  bool get isStaff => scope.value?.isStaff ?? false;

  SemesterConfig get semester => _semester.config.value;

  @override
  void onInit() {
    super.onInit();
    selectedWeek.value = _semester.config.value.currentWeekNumber();
    _loadScope();
    _semesterWorker = ever(_semester.config, (_) {
      selectedWeek.value = _semester.config.value.currentWeekNumber();
      _apply();
    });
    _scheduleSub = ScheduleService.watchAll().listen(
      (list) {
        _all = list;
        _apply();
        isLoading.value = false;
      },
      onError: (error) {
        debugPrint('Timetable admin: failed to load sessions: $error');
        isLoading.value = false;
      },
    );
    _attendanceSub = SessionAttendanceService.watchAll().listen(
      (list) {
        attendanceByKey.value = {
          for (final a in list)
            SessionAttendance.keyOf(a.sessionId, a.date): a,
        };
      },
      onError: (error) {
        debugPrint('Timetable admin: failed to load attendance: $error');
      },
    );
    _ticker = Timer.periodic(
      const Duration(seconds: 30),
      (_) => now.value = DateTime.now(),
    );
  }

  Future<void> _loadScope() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      scope.value = const UserScope();
      isLoading.value = false;
      return;
    }
    final resolved = await OrgService.resolveScope(uid);
    scope.value = resolved;
    final schoolId = resolved.schoolId;

    _schoolSub?.cancel();
    _schoolSub = OrgService.watchSchools().listen(
      (list) {
        for (final school in list) {
          if (school.id == schoolId) schoolName.value = school.name;
        }
      },
      onError: (_) {},
    );
    _facultySub?.cancel();
    _facultySub = OrgService.watchFaculties(schoolId: schoolId).listen(
      (list) => faculties.value = list,
      onError: (_) {},
    );
    _classSub?.cancel();
    _classSub = OrgService.watchClasses(schoolId: schoolId).listen(
      (list) => classes.value = list,
      onError: (_) {},
    );
    _apply();
  }

  void _apply() {
    final s = scope.value;
    if (s == null) return;
    final sem = _semester.config.value;
    sessions.value = ScheduleService.scopeSessions(
      ScheduleService.inSemester(_all, sem),
      schoolId: s.schoolId,
      facultyId: s.isFacultyScoped ? s.facultyId : '',
    );
  }

  void setTab(int index) => selectedTab.value = index;

  void setWeek(int week) =>
      selectedWeek.value = week.clamp(1, semester.totalWeeks);

  void previousWeek() => setWeek(selectedWeek.value - 1);

  void nextWeek() => setWeek(selectedWeek.value + 1);

  void goThisWeek() => selectedWeek.value = semester.currentWeekNumber();

  /// Sessions of the selected week with their attendance status, ordered by
  /// date and period.
  List<SessionReportRow> reportRows() {
    final sem = semester;
    final week = selectedWeek.value;
    final currentNow = now.value;
    final rows = <SessionReportRow>[];
    for (final s in sessions) {
      if (!s.isActiveInWeek(week)) continue;
      final date = SessionAttendanceWindow.dateInWeek(s, sem, week);
      if (date == null) continue;
      final att =
          attendanceByKey[SessionAttendance.keyOf(
            s.id,
            SessionAttendance.dateKey(date),
          )];
      SessionReportStatus status;
      if (att != null) {
        status = SessionReportStatus.attended;
      } else if (currentNow.isAfter(
        SessionAttendanceWindow.closesAt(s, date),
      )) {
        status = SessionReportStatus.missing;
      } else {
        status = SessionReportStatus.upcoming;
      }
      rows.add(
        SessionReportRow(
          session: s,
          date: date,
          attendance: att,
          status: status,
        ),
      );
    }
    rows.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      return a.session.tietBatDau.compareTo(b.session.tietBatDau);
    });
    return rows;
  }

  int countStatus(List<SessionReportRow> rows, SessionReportStatus status) =>
      rows.where((r) => r.status == status).length;

  List<ScheduleSession> filteredSessions() {
    final q = search.value.trim().toLowerCase();
    if (q.isEmpty) return sessions;
    return sessions.where((s) {
      return s.tenMon.toLowerCase().contains(q) ||
          s.maLop.toLowerCase().contains(q) ||
          s.maLHP.toLowerCase().contains(q) ||
          s.giangVien.toLowerCase().contains(q) ||
          s.maGV.toLowerCase().contains(q) ||
          s.phongHoc.toLowerCase().contains(q) ||
          s.id.toLowerCase().contains(q);
    }).toList();
  }

  List<String> allClassCodes() {
    final set = <String>{};
    for (final s in sessions) {
      final code = s.maLop.trim();
      if (code.isNotEmpty) set.add(code);
    }
    for (final c in classes) {
      final code = c.maLop.trim();
      if (code.isNotEmpty) set.add(code);
    }
    final list = set.toList()..sort();
    return list;
  }

  String facultyOfClass(String maLop) {
    for (final c in classes) {
      if (c.maLop == maLop && c.facultyId.isNotEmpty) return c.facultyId;
    }
    for (final s in sessions) {
      if (s.maLop == maLop && s.facultyId.isNotEmpty) return s.facultyId;
    }
    return '';
  }

  int sessionCountOfClass(String maLop) =>
      sessions.where((s) => s.maLop == maLop).length;

  String facultyNameOf(String facultyId) {
    for (final f in faculties) {
      if (f.id == facultyId) return f.name;
    }
    return '';
  }

  Future<void> assignFaculty(String maLop, String facultyId) async {
    final s = scope.value;
    if (s == null || !s.isStaff) return;
    notice.value = '';
    savingClass.value = maLop;
    try {
      await OrgService.saveClass(
        maLop: maLop,
        schoolId: s.schoolId,
        facultyId: facultyId,
      );
    } catch (e) {
      notice.value = 'classFacultySaveFailed'.trArgs(['$e']);
    } finally {
      savingClass.value = '';
    }
  }

  @override
  void onClose() {
    _ticker?.cancel();
    _semesterWorker?.dispose();
    _scheduleSub?.cancel();
    _attendanceSub?.cancel();
    _facultySub?.cancel();
    _classSub?.cancel();
    _schoolSub?.cancel();
    super.onClose();
  }
}
