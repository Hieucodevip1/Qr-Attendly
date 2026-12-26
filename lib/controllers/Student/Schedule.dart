import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/services/ScheduleService.dart';
import 'package:qr_attendly/models/UserScope.dart';

/// Student timetable with three views: my class, by class, by room.
/// Only sessions of the active semester (học kỳ đang áp dụng) are shown.
class ScheduleController extends GetxController {
  static const _classStorageKey = 'student_selected_class';
  static const _roomStorageKey = 'student_selected_room';

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GetStorage _box = GetStorage();
  final SemesterController _semesterController = Get.find<SemesterController>();

  var isLoading = true.obs;
  var allSessions = <ScheduleSession>[].obs;
  var sessions = <ScheduleSession>[].obs;
  var availableClasses = <String>[].obs;
  var availableRooms = <String>[].obs;

  /// my | class | room
  var viewMode = 'class'.obs;
  var selectedMaLop = ''.obs;
  var selectedRoom = ''.obs;
  var selectedDay = Timetable.todayWeekday().obs;

  var hasPersonalSchedule = false.obs;
  String? _schoolId;
  var studentMaLop = ''.obs;
  var studentMaLHPs = <String>[].obs;

  /// Whether the active semester has any session at all, and whether the
  /// student's class appears in any semester (used for clearer empty states).
  var semesterHasAnySessions = false.obs;
  var hasAnyScheduleForClass = false.obs;

  StreamSubscription<List<ScheduleSession>>? _sub;
  Worker? _semesterWorker;

  SemesterConfig get semester => _semesterController.config.value;

  @override
  void onInit() {
    super.onInit();
    _loadStudent();
    _semesterWorker = ever(_semesterController.config, (_) {
      _applyDefaults();
      _applyFilters();
    });
    _sub = ScheduleService.watchAll().listen(
      (list) {
        allSessions.assignAll(list);
        _applyDefaults();
        _applyFilters();
        isLoading.value = false;
      },
      onError: (error) {
        debugPrint('Failed to load schedule: $error');
        isLoading.value = false;
      },
    );
  }

  Future<void> _loadStudent() async {
    try {
      final user = _auth.currentUser;
      if (user == null) return;
      final snap = await _firestore.collection('students').doc(user.uid).get();
      if (!snap.exists) return;
      final data = snap.data() ?? const {};
      _schoolId = UserScope.schoolIdOf(data);

      final maLop = (data['maLop'] ?? data['className'] ?? data['lop'] ?? '')
          .toString()
          .trim();
      if (maLop.isNotEmpty) {
        studentMaLop.value = maLop;
        selectedMaLop.value = maLop;
      }

      final rawLhp = data['maLHP'] ?? data['maLHPs'];
      if (rawLhp is List) {
        studentMaLHPs.assignAll(rawLhp.map((e) => e.toString()).toList());
      }

      final hasPersonal =
          studentMaLop.value.isNotEmpty || studentMaLHPs.isNotEmpty;
      hasPersonalSchedule.value = hasPersonal;
      if (hasPersonal) {
        viewMode.value = 'my';
      }
      _applyDefaults();
      _applyFilters();
    } catch (error) {
      debugPrint('Failed to load student profile: $error');
    }
  }

  void _applyDefaults() {
    if (selectedMaLop.value.isEmpty) {
      final saved = _box.read<String>(_classStorageKey) ?? '';
      if (saved.isNotEmpty && availableClasses.contains(saved)) {
        selectedMaLop.value = saved;
      } else if (availableClasses.isNotEmpty) {
        selectedMaLop.value = availableClasses.first;
      }
    }
    if (selectedRoom.value.isEmpty) {
      final saved = _box.read<String>(_roomStorageKey) ?? '';
      if (saved.isNotEmpty && availableRooms.contains(saved)) {
        selectedRoom.value = saved;
      } else if (availableRooms.isNotEmpty) {
        selectedRoom.value = availableRooms.first;
      }
    }
    if (viewMode.value == 'my' && !hasPersonalSchedule.value) {
      viewMode.value = 'class';
    }
    if (viewMode.value == 'class' &&
        !availableClasses.contains(selectedMaLop.value) &&
        availableClasses.isNotEmpty) {
      selectedMaLop.value = availableClasses.first;
    }
  }

  void _applyFilters() {
    final sem = _semesterController.config.value;
    // Do not display any timetable before the authenticated school is known.
    final school = _schoolId;
    final schoolSessions = school == null
        ? <ScheduleSession>[]
        : ScheduleService.scopeSessions(allSessions, schoolId: school);
    final all = ScheduleService.inSemester(schoolSessions, sem);
    availableClasses.assignAll(ScheduleService.classesOf(all));
    availableRooms.assignAll(ScheduleService.roomsOf(all));
    _applyDefaults();
    semesterHasAnySessions.value = all.isNotEmpty;
    final cls = studentMaLop.value;
    hasAnyScheduleForClass.value =
        cls.isNotEmpty && schoolSessions.any((s) => s.maLop == cls);

    switch (viewMode.value) {
      case 'my':
        if (studentMaLHPs.isNotEmpty) {
          sessions.value =
              all.where((s) => studentMaLHPs.contains(s.maLHP)).toList();
        } else {
          sessions.value = ScheduleService.filterByClass(all, cls);
        }
        break;
      case 'room':
        sessions.value = ScheduleService.filterByRoom(all, selectedRoom.value);
        break;
      case 'class':
      default:
        sessions.value = ScheduleService.filterByClass(all, selectedMaLop.value);
        break;
    }
  }

  void setViewMode(String mode) {
    if (mode == 'my' && !hasPersonalSchedule.value) return;
    viewMode.value = mode;
    _applyDefaults();
    _applyFilters();
  }

  void setMaLop(String value) {
    selectedMaLop.value = value;
    _box.write(_classStorageKey, value);
    _applyFilters();
  }

  void setRoom(String value) {
    selectedRoom.value = value;
    _box.write(_roomStorageKey, value);
    _applyFilters();
  }

  void setSelectedDay(int day) => selectedDay.value = day;

  List<ScheduleSession> sessionsForDay(int thu) =>
      sessions.where((s) => s.thu == thu).toList();

  @override
  void onClose() {
    _semesterWorker?.dispose();
    _sub?.cancel();
    super.onClose();
  }
}
