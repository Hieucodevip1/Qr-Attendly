import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/ScheduleController.dart';
import 'package:qr_attendly/views/shared/ScheduleTimetable.dart';

class LectureSchedule extends StatelessWidget {
  final LectureScheduleController controller = Get.find();

  LectureSchedule({super.key});

  String? _emptyMessage() {
    if (controller.sessions.isNotEmpty) return null;
    final semLabel = controller.semester.label;
    if (!controller.semesterHasAnySessions.value) {
      return 'noScheduleThisSemester'.trArgs([semLabel]);
    }
    if (controller.hasAnyTeachingSessions.value) {
      return 'noTeachingScheduleSemester'.trArgs([semLabel]);
    }
    return 'noTeachingSchedule'.tr;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'myTeachingSchedule'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Obx(
          () => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    avatar: const Icon(Icons.event_note, size: 16),
                    label: Text(controller.semester.label),
                    visualDensity: VisualDensity.compact,
                  ),
                  if (controller.lecturerName.value.isNotEmpty)
                    Chip(
                      avatar: const Icon(Icons.person_outline, size: 16),
                      label: Text(controller.lecturerName.value),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'sessionAttendanceHint'.tr,
                        style: const TextStyle(fontSize: 12.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ScheduleTimetable(
                sessions: controller.sessions,
                selectedDay: controller.selectedDay.value,
                onDaySelected: controller.setSelectedDay,
                isLoading: controller.isLoading.value,
                semester: controller.semester,
                emptyMessage: _emptyMessage(),
                attendance: controller.attendanceByKey,
                now: controller.now.value,
                onAttendanceTap: controller.openAttendance,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
