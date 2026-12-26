import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/Schedule.dart';
import 'package:qr_attendly/views/shared/ScheduleFilterBar.dart';
import 'package:qr_attendly/views/shared/ScheduleTimetable.dart';

class StudentSchedule extends StatelessWidget {
  final ScheduleController controller = Get.find();

  StudentSchedule({super.key});

  String? _emptyMessage() {
    final c = controller;
    if (c.sessions.isNotEmpty) return null;
    final semLabel = c.semester.label;
    final cls = c.studentMaLop.value;
    if (c.viewMode.value == 'my') {
      if (cls.isEmpty && c.studentMaLHPs.isEmpty) return 'noClassInProfile'.tr;
      if (!c.semesterHasAnySessions.value) {
        return 'noScheduleThisSemester'.trArgs([semLabel]);
      }
      if (c.studentMaLHPs.isNotEmpty) {
        return 'noScheduleForStudentSemester'.trArgs([semLabel]);
      }
      if (c.hasAnyScheduleForClass.value) {
        return 'noScheduleForClassSemester'.trArgs([semLabel, cls]);
      }
      return 'noScheduleForClass'.trArgs([cls]);
    }
    if (!c.semesterHasAnySessions.value) {
      return 'noScheduleThisSemester'.trArgs([semLabel]);
    }
    if (c.viewMode.value == 'room') {
      return 'noScheduleForRoom'.trArgs([c.selectedRoom.value]);
    }
    return 'noScheduleForClass'.trArgs([c.selectedMaLop.value]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'schedule'.tr,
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
                  if (controller.hasPersonalSchedule.value &&
                      controller.studentMaLop.value.isNotEmpty)
                    Chip(
                      avatar: const Icon(Icons.groups_outlined, size: 16),
                      label: Text(
                        'classPrefix'.trArgs([controller.studentMaLop.value]),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ScheduleFilterBar(
                viewMode: controller.viewMode.value,
                hasPersonal: controller.hasPersonalSchedule.value,
                personalLabel: 'mySchedule'.tr,
                classes: controller.availableClasses,
                rooms: controller.availableRooms,
                selectedMaLop: controller.selectedMaLop.value,
                selectedRoom: controller.selectedRoom.value,
                onModeChanged: controller.setViewMode,
                onMaLopChanged: controller.setMaLop,
                onRoomChanged: controller.setRoom,
              ),
              const SizedBox(height: 18),
              ScheduleTimetable(
                sessions: controller.sessions,
                selectedDay: controller.selectedDay.value,
                onDaySelected: controller.setSelectedDay,
                isLoading: controller.isLoading.value,
                semester: controller.semester,
                emptyMessage: _emptyMessage(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
