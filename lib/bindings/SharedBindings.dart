import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Shared/NotificationController%20.dart';

import 'package:qr_attendly/controllers/Shared/StudentAttendance.dart';

class NotificationBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<NotificationController>(() => NotificationController());
  }
}

class StudentAttendanceBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<AttendanceController>(() => AttendanceController());
  }
}
