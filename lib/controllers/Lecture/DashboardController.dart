// lecture_dashboard_controller.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/ScheduleService.dart';

class LectureDashboardController extends GetxController {
  final SemesterController _semesterController = Get.find<SemesterController>();

  var lectureName = ''.obs;
  var lectureId = ''.obs;
  var isLoading = true.obs;
  var teachingCount = 0.obs;
  var timetableReady = false.obs;
  var scope = Rxn<UserScope>();

  bool get isStaff => scope.value?.isStaff ?? false;

  List<ScheduleSession> _allSessions = [];
  StreamSubscription<List<ScheduleSession>>? _scheduleSub;
  Worker? _semesterWorker;

  @override
  void onInit() {
    super.onInit();
    fetchLectureName();
    _scheduleSub = ScheduleService.watchAll().listen((list) {
      _allSessions = list;
      _updateTeachingCount();
    }, onError: (_) {});
    _semesterWorker = ever(_semesterController.config, (_) {
      _updateTeachingCount();
    });
  }

  Future<void> fetchLectureName() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final doc = await FirebaseFirestore.instance
          .collection('lectures')
          .doc(uid)
          .get();
      if (doc.exists) {
        final data = doc.data() ?? {};
        lectureName.value = (data['name'] ?? '').toString().isNotEmpty
            ? data['name'].toString()
            : 'msgUnknown'.tr;
        lectureId.value = (data['lectureId'] ?? '').toString().trim();
        scope.value = await OrgService.resolveScope(uid);
        _updateTeachingCount();
      }
    } catch (e) {
      Get.snackbar('errorTitle'.tr, 'errFetchLecturerName'.trArgs(['$e']));
    } finally {
      isLoading.value = false;
    }
  }

  void _updateTeachingCount() {
    final sem = _semesterController.config.value;
    final schoolId =
        scope.value?.schoolId ?? UserScope.defaultSchoolId;
    final inSemester = ScheduleService.scopeSessions(
      ScheduleService.inSemester(_allSessions, sem),
      schoolId: schoolId,
    );
    teachingCount.value = ScheduleService.filterByLecturer(
      inSemester,
      lectureId: lectureId.value,
      name: lectureName.value,
    ).length;
    timetableReady.value = true;
  }

  @override
  void onClose() {
    _semesterWorker?.dispose();
    _scheduleSub?.cancel();
    super.onClose();
  }
}
