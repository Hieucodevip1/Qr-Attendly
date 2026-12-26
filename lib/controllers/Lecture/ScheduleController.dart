import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/ScheduleService.dart';
import 'package:qr_attendly/services/SessionAttendanceService.dart';

/// Lecturer timetable: only the sessions taught by the logged-in lecturer
/// in the active semester, plus the attendance status of each session.
class LectureScheduleController extends GetxController {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final SemesterController _semesterController = Get.find<SemesterController>();

  var isLoading = true.obs;
  var sessions = <ScheduleSession>[].obs;
  var selectedDay = Timetable.todayWeekday().obs;

  var hasPersonalSchedule = false.obs;
  var lecturerName = ''.obs;
  var lecturerId = ''.obs;
  var schoolId = UserScope.defaultSchoolId.obs;

  /// Whether the active semester has any sessions at all, and whether this
  /// lecturer teaches in any semester (used for clearer empty states).
  var semesterHasAnySessions = false.obs;
  var hasAnyTeachingSessions = false.obs;

  /// Attendance sheets keyed by `SessionAttendance.keyOf(sessionId, date)`.
  var attendanceByKey = <String, SessionAttendance>{}.obs;

  /// Ticks every 20 seconds so the "Điểm danh buổi này" window stays current.
  var now = DateTime.now().obs;

  List<ScheduleSession> _all = [];
  StreamSubscription<List<ScheduleSession>>? _sub;
  StreamSubscription<List<SessionAttendance>>? _attendanceSub;
  Timer? _ticker;
  Worker? _semesterWorker;

  SemesterConfig get semester => _semesterController.config.value;

  @override
  void onInit() {
    super.onInit();
    _loadLecture();
    _semesterWorker = ever(_semesterController.config, (_) => _apply());
    _sub = ScheduleService.watchAll().listen(
      (list) {
        _all = list;
        _apply();
        isLoading.value = false;
      },
      onError: (error) {
        debugPrint('Failed to load schedule: $error');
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
        debugPrint('Failed to load session attendance: $error');
      },
    );
    _ticker = Timer.periodic(
      const Duration(seconds: 20),
      (_) => now.value = DateTime.now(),
    );
  }

  void _apply() {
    final sem = _semesterController.config.value;
    final school = schoolId.value;
    final inSemester = ScheduleService.scopeSessions(
      ScheduleService.inSemester(_all, sem),
      schoolId: school,
    );
    semesterHasAnySessions.value = inSemester.isNotEmpty;
    sessions.value = ScheduleService.filterByLecturer(
      inSemester,
      lectureId: lecturerId.value,
      name: lecturerName.value,
    );
    hasAnyTeachingSessions.value =
        ScheduleService.filterByLecturer(
          ScheduleService.scopeSessions(_all, schoolId: school),
          lectureId: lecturerId.value,
          name: lecturerName.value,
        ).isNotEmpty;
  }

  Future<void> _loadLecture() async {
    try {
      final user = _auth.currentUser;
      if (user == null) return;
      final snap = await _firestore.collection('lectures').doc(user.uid).get();
      if (!snap.exists) return;
      final data = snap.data() ?? const {};
      lecturerName.value = (data['name'] ?? '').toString().trim();
      lecturerId.value = (data['lectureId'] ?? '').toString().trim();
      final school = (data['schoolId'] ?? '').toString().trim();
      schoolId.value = school.isEmpty ? UserScope.defaultSchoolId : school;
      hasPersonalSchedule.value = lecturerName.value.isNotEmpty;

      // Re-apply the filter now that the lecturer identity is known.
      _apply();
    } catch (error) {
      debugPrint('Failed to load lecturer profile: $error');
    }
  }

  void setSelectedDay(int day) => selectedDay.value = day;

  List<ScheduleSession> sessionsForDay(int thu) =>
      sessions.where((s) => s.thu == thu).toList();

  /// Opens the session attendance page (QR + live check-in list).
  void openAttendance(ScheduleSession session, DateTime date) {
    Get.toNamed('/SessionQr', arguments: {'session': session, 'date': date});
  }

  @override
  void onClose() {
    _ticker?.cancel();
    _semesterWorker?.dispose();
    _sub?.cancel();
    _attendanceSub?.cancel();
    super.onClose();
  }
}
