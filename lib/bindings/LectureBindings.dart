import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/GenerateQrControler.dart';
import 'package:qr_attendly/controllers/Lecture/LectureAttendanceControler.dart';
import 'package:qr_attendly/controllers/Lecture/NavigationControler.dart';
import 'package:qr_attendly/controllers/Lecture/SaveShareController.dart';
import 'package:qr_attendly/controllers/Lecture/ScheduleController.dart';
import 'package:qr_attendly/controllers/Lecture/SessionQrController.dart';
import 'package:qr_attendly/controllers/Lecture/StudentListControllers.dart';
import 'package:qr_attendly/controllers/Shared/TimetableAdminController.dart';

class LectureNavBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<LecturenavController>(() => LecturenavController());
  }
}

class LectureAttendanceBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<LectureAttendanceController>(
      () => LectureAttendanceController(),
    );
  }
}

class LectureGenerateQrBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<GenerateQrController>(() => GenerateQrController());
  }
}

class LectureSaveShareBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<SaveShareController>(() => SaveShareController());
  }
}

class LectureSheduleBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<LectureScheduleController>(() => LectureScheduleController());
  }
}

class LectureStudentListBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<StudentListController>(() => StudentListController());
  }
}

class SessionQrBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<SessionQrController>(() => SessionQrController());
  }
}

class TimetableAdminBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<TimetableAdminController>(() => TimetableAdminController());
  }
}
