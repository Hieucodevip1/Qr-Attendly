import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/controllers/Shared/TimetableAdminController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';

/// Staff screen: attendance report by week, full session list and the
/// class → faculty catalogue, scoped to the staff member's school/faculty.
class TimetableAdmin extends StatelessWidget {
  final TimetableAdminController controller = Get.find();

  TimetableAdmin({super.key});

  String _ddmm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  String _weekRange(SemesterConfig sem, int week) {
    final start = sem.weekStartDate(week);
    final end = start.add(const Duration(days: 6));
    return '${_ddmm(start)} – ${_ddmm(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'timetableAdmin'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: Obx(() {
        // Read observables eagerly so Obx tracks every dependency.
        final scope = controller.scope.value;
        final loading = controller.isLoading.value;
        controller.now.value;
        final facultyList = controller.faculties.toList();
        final sem = controller.semester;
        final week = controller.selectedWeek.value;
        final tab = controller.selectedTab.value;
        final rows = controller.reportRows();
        final notice = controller.notice.value;
        final onlyMissing = controller.onlyMissing.value;
        final savingClass = controller.savingClass.value;
        final schoolName = controller.schoolName.value;
        final visibleSessions = controller.filteredSessions();
        final classCodes = controller.allClassCodes();

        if (loading || scope == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!scope.isStaff) {
          return _notAllowed(theme, scope);
        }

        final schoolLabel =
            schoolName.isNotEmpty ? schoolName : scope.schoolId;
        final facultyLabel = scope.isAdmin || scope.facultyId.isEmpty
            ? 'wholeSchool'.tr
            : (controller.facultyNameOf(scope.facultyId).isNotEmpty
                  ? controller.facultyNameOf(scope.facultyId)
                  : (scope.facultyName.isNotEmpty
                        ? scope.facultyName
                        : scope.facultyId));

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _headerCard(
                theme,
                scope,
                sem,
                schoolLabel: schoolLabel,
                facultyLabel: facultyLabel,
              ),
              const SizedBox(height: 12),
              _tabs(tab),
              const SizedBox(height: 12),
              if (notice.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    notice,
                    style: const TextStyle(fontSize: 12.5, color: Colors.red),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (tab == 0)
                _reportTab(theme, rows, sem, week, onlyMissing)
              else if (tab == 1)
                _sessionsTab(theme, visibleSessions)
              else
                _classesTab(theme, classCodes, facultyList, savingClass),
            ],
          ),
        );
      }),
    );
  }

  Widget _notAllowed(ColorScheme theme, UserScope scope) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              'adminOnlyNotice'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 8),
            Chip(
              avatar: const Icon(Icons.badge_outlined, size: 16),
              label: Text(scope.roleLabelKey.tr),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerCard(
    ColorScheme theme,
    UserScope scope,
    SemesterConfig sem, {
    required String schoolLabel,
    required String facultyLabel,
  }) {
    return Card(
      color: theme.onSecondary,
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  color: Color(0xFF2563EB),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'timetableAdmin'.tr,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${'currentSemester'.tr}: ${sem.label}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.onSurface.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _chip(Icons.badge_outlined, scope.roleLabelKey.tr),
                _chip(Icons.account_balance_outlined, schoolLabel),
                _chip(Icons.apartment_outlined, facultyLabel),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: ElevatedButton.icon(
                onPressed: () => Get.toNamed('/ImportSchedule'),
                icon: const Icon(Icons.upload_file, size: 18),
                label: Text('importSchedule'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF2563EB)),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF2563EB),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabs(int tab) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        ChoiceChip(
          label: Text('reportTab'.tr),
          selected: tab == 0,
          onSelected: (_) => controller.setTab(0),
          showCheckmark: false,
        ),
        ChoiceChip(
          label: Text('sessionsTab'.tr),
          selected: tab == 1,
          onSelected: (_) => controller.setTab(1),
          showCheckmark: false,
        ),
        ChoiceChip(
          label: Text('classesTab'.tr),
          selected: tab == 2,
          onSelected: (_) => controller.setTab(2),
          showCheckmark: false,
        ),
      ],
    );
  }

  Widget _reportTab(
    ColorScheme theme,
    List<SessionReportRow> rows,
    SemesterConfig sem,
    int week,
    bool onlyMissing,
  ) {
    final attended = controller.countStatus(
      rows,
      SessionReportStatus.attended,
    );
    final missing = controller.countStatus(rows, SessionReportStatus.missing);
    final upcoming = controller.countStatus(rows, SessionReportStatus.upcoming);
    final visible =
        onlyMissing
            ? rows
                .where((r) => r.status == SessionReportStatus.missing)
                .toList()
            : rows;
    final isCurrentWeek = week == sem.currentWeekNumber();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'previousWeek'.tr,
              icon: const Icon(Icons.chevron_left),
              onPressed: week > 1 ? controller.previousWeek : null,
            ),
            Column(
              children: [
                Text(
                  '${'weekView'.tr} $week',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _weekRange(sem, week),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
            IconButton(
              tooltip: 'nextWeek'.tr,
              icon: const Icon(Icons.chevron_right),
              onPressed: week < sem.totalWeeks ? controller.nextWeek : null,
            ),
          ],
        ),
        if (!isCurrentWeek)
          Center(
            child: TextButton(
              onPressed: controller.goThisWeek,
              child: Text('thisWeek'.tr),
            ),
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _summaryChip(
              Icons.check_circle,
              Colors.green.shade700,
              '${'reportAttended'.tr}: $attended',
            ),
            _summaryChip(
              Icons.error_outline,
              Colors.red.shade700,
              '${'reportMissing'.tr}: $missing',
            ),
            _summaryChip(
              Icons.schedule,
              Colors.blueGrey.shade600,
              '${'reportUpcoming'.tr}: $upcoming',
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilterChip(
          label: Text('reportOnlyMissing'.tr),
          selected: onlyMissing,
          onSelected: (value) => controller.onlyMissing.value = value,
          showCheckmark: false,
        ),
        const SizedBox(height: 8),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Center(
              child: Text(
                onlyMissing ? 'reportNoMissing'.tr : 'noScheduleWeek'.tr,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          for (final row in visible) _reportCard(theme, row),
      ],
    );
  }

  Widget _summaryChip(IconData icon, Color color, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportCard(ColorScheme theme, SessionReportRow row) {
    final s = row.session;
    Color color;
    String label;
    if (row.status == SessionReportStatus.attended) {
      color = Colors.green.shade700;
      label =
          row.count > 0
              ? 'sessionAttendedWithCount'.trArgs(['${row.count}'])
              : 'sessionAttended'.tr;
    } else if (row.status == SessionReportStatus.missing) {
      color = Colors.red.shade700;
      label = 'sessionNotAttended'.tr;
    } else {
      color = Colors.blueGrey.shade500;
      label = 'sessionUpcoming'.tr;
    }
    final missing = row.status == SessionReportStatus.missing;
    return Card(
      color: missing ? Colors.red.withValues(alpha: 0.04) : theme.onSecondary,
      elevation: 1,
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: color.withValues(alpha: missing ? 0.5 : 0.2),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  Text(
                    _ddmm(row.date),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    Timetable.weekdayShort(s.thu),
                    style: TextStyle(fontSize: 11, color: color),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.tenMon,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${s.tietLabel} (${s.thoiGianLabel}) · ${s.phongHoc}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  Text(
                    [
                      if (s.maLop.isNotEmpty) s.maLop,
                      if (s.nhom.isNotEmpty) 'groupLabel'.trArgs([s.nhom]),
                      if (s.maLHP.isNotEmpty) s.maLHP,
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  Text(
                    [
                      if (s.giangVien.isNotEmpty) s.giangVien,
                      if (s.maGV.isNotEmpty) s.maGV,
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionsTab(ColorScheme theme, List<ScheduleSession> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          onChanged: (value) => controller.search.value = value,
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: 'adminSearchHint'.tr,
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'timetableSessionsCount'.trArgs(['${list.length}']),
          style: TextStyle(
            fontSize: 12.5,
            color: theme.onSurface.withValues(alpha: 0.7),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Center(
              child: Text(
                'noScheduleData'.tr,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          for (final s in list) _sessionCard(theme, s),
      ],
    );
  }

  Widget _sessionCard(ColorScheme theme, ScheduleSession s) {
    return Card(
      color: theme.onSecondary,
      elevation: 1,
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tenMon,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
            ),
            const SizedBox(height: 4),
            Text(
              '${s.thuLabel} · ${s.tietLabel} (${s.thoiGianLabel}) · ${s.phongHoc}',
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 2),
            Text(
              [
                if (s.maLop.isNotEmpty) s.maLop,
                if (s.nhom.isNotEmpty) 'groupLabel'.trArgs([s.nhom]),
                if (s.maLHP.isNotEmpty) s.maLHP,
                s.tuanLabel,
              ].join(' · '),
              style: TextStyle(
                fontSize: 12,
                color: theme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              [
                if (s.giangVien.isNotEmpty) s.giangVien,
                if (s.maGV.isNotEmpty)
                  '${'lecturerCodeLabel'.tr}: ${s.maGV}'
                else
                  'maGvUnmatchedTag'.tr,
              ].join(' · '),
              style: TextStyle(
                fontSize: 12,
                color:
                    s.maGV.isNotEmpty
                        ? theme.onSurface.withValues(alpha: 0.7)
                        : Colors.orange.shade800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${'sessionCodeLabel'.tr}: ${s.id}',
              style: TextStyle(
                fontSize: 11,
                color: theme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _classesTab(
    ColorScheme theme,
    List<String> classCodes,
    List<FacultyInfo> facultyList,
    String savingClass,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB).withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline,
                size: 18,
                color: Color(0xFF2563EB),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'classFacultyHint'.tr,
                  style: const TextStyle(fontSize: 12.5, height: 1.35),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (classCodes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Center(
              child: Text(
                'noClassesYet'.tr,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          for (final maLop in classCodes)
            Builder(
              builder: (_) {
                final currentId = controller.facultyOfClass(maLop);
                final value =
                    facultyList.any((f) => f.id == currentId) ? currentId : '';
                final count = controller.sessionCountOfClass(maLop);
                return Card(
                  color: theme.onSecondary,
                  elevation: 1,
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: Colors.grey.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                maLop,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'timetableSessionsCount'.trArgs(['$count']),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (savingClass == maLop)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          DropdownButton<String>(
                            value: value,
                            underline: const SizedBox.shrink(),
                            borderRadius: BorderRadius.circular(12),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(
                                  'unassignedFaculty'.tr,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              for (final f in facultyList)
                                DropdownMenuItem(
                                  value: f.id,
                                  child: Text(
                                    f.name,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                            ],
                            onChanged: (next) =>
                                controller.assignFaculty(maLop, next ?? ''),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }
}
