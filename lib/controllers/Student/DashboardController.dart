import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/ScheduleService.dart';

class StudentDashboardController extends GetxController {
  final SemesterController _semesterController = Get.find<SemesterController>();

  var studentName = ''.obs;
  var isLoading = true.obs;
  var studentMaLop = ''.obs;
  var studentMaLHPs = <String>[].obs;
  var timetableCount = 0.obs;
  var timetableReady = false.obs;
  var scope = Rxn<UserScope>();

  String? _schoolId;
  List<ScheduleSession> _allSessions = [];
  StreamSubscription<List<ScheduleSession>>? _scheduleSub;
  Worker? _semesterWorker;

  @override
  void onInit() {
    super.onInit();
    fetchStudentName();
    _scheduleSub = ScheduleService.watchAll().listen((list) {
      _allSessions = list;
      _updateTimetableCount();
    }, onError: (_) {});
    _semesterWorker = ever(_semesterController.config, (_) {
      _updateTimetableCount();
    });
  }

  Future<void> fetchStudentName() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      scope.value = await OrgService.resolveScope(uid);

      final doc = await FirebaseFirestore.instance
          .collection('students')
          .doc(uid)
          .get();
      if (doc.exists) {
        final data = doc.data() ?? {};
        _schoolId = UserScope.schoolIdOf(data);
        studentName.value = (data['name'] ?? '').toString().isNotEmpty
            ? data['name'].toString()
            : 'msgUnknown'.tr;
        studentMaLop.value =
            (data['maLop'] ?? data['className'] ?? data['lop'] ?? '')
                .toString()
                .trim();
        final rawLhp = data['maLHP'] ?? data['maLHPs'];
        final lhps = <String>[];
        if (rawLhp is List) {
          for (final item in rawLhp) {
            final s = item.toString().trim();
            if (s.isNotEmpty) lhps.add(s);
          }
        } else if (rawLhp != null) {
          for (final part in rawLhp.toString().split(',')) {
            final s = part.trim();
            if (s.isNotEmpty) lhps.add(s);
          }
        }
        studentMaLHPs.assignAll(lhps);
        _updateTimetableCount();
      }
    } catch (e) {
      Get.snackbar('errorTitle'.tr, 'errFetchStudentName'.trArgs(['$e']));
    } finally {
      isLoading.value = false;
    }
  }

  void _updateTimetableCount() {
    final sem = _semesterController.config.value;
    final school = _schoolId;
    if (school == null) {
      timetableCount.value = 0;
      timetableReady.value = false;
      return;
    }
    final inSemester = ScheduleService.inSemester(
      ScheduleService.scopeSessions(_allSessions, schoolId: school), sem,
    );
    List<ScheduleSession> mine;
    if (studentMaLHPs.isNotEmpty) {
      mine = inSemester
          .where((s) => studentMaLHPs.contains(s.maLHP))
          .toList();
    } else if (studentMaLop.value.isNotEmpty) {
      mine = inSemester
          .where((s) => s.maLop == studentMaLop.value)
          .toList();
    } else {
      mine = [];
    }
    timetableCount.value = mine.length;
    timetableReady.value = true;
  }

  @override
  void onClose() {
    _semesterWorker?.dispose();
    _scheduleSub?.cancel();
    super.onClose();
  }
}
