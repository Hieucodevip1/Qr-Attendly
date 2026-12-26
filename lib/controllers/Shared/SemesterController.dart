import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/SemesterService.dart';

/// Holds the active semester (học kỳ + năm học + tuần bắt đầu + số tuần) of
/// the signed-in user's school. Registered permanently in `main.dart` so every
/// schedule screen reacts to semester changes immediately.
class SemesterController extends GetxController {
  final config = SemesterConfig.fallback.obs;
  final schoolId = UserScope.defaultSchoolId.obs;
  final isLoading = true.obs;

  StreamSubscription<SemesterConfig>? _sub;
  StreamSubscription<User?>? _authSub;
  int _generation = 0;

  @override
  void onInit() {
    super.onInit();
    _listen(UserScope.defaultSchoolId);
    // Re-resolve the school scope and re-subscribe whenever auth changes.
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) async {
      final generation = ++_generation;
      if (user == null) {
        _listen(UserScope.defaultSchoolId);
        return;
      }
      var school = UserScope.defaultSchoolId;
      try {
        final scope = await OrgService.resolveScope(user.uid);
        school = scope.schoolId;
      } catch (_) {
        // Keep the default school when the profile cannot be read yet.
      }
      if (generation != _generation) return;
      _listen(school);
    });
  }

  void _listen(String school) {
    schoolId.value = school;
    _sub?.cancel();
    _sub = SemesterService.watch(schoolId: school).listen(
      (value) {
        config.value = value;
        isLoading.value = false;
      },
      onError: (_) {
        isLoading.value = false;
      },
    );
  }

  Future<void> saveSemester(SemesterConfig next) async {
    await SemesterService.save(next, schoolId: schoolId.value);
    config.value = next;
  }

  @override
  void onClose() {
    _authSub?.cancel();
    _sub?.cancel();
    super.onClose();
  }
}
