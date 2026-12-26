import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/utils/session_attendance_window.dart';

/// Timetable body with two modes: day list and full-week grid.
class ScheduleTimetable extends StatefulWidget {
  final List<ScheduleSession> sessions;
  final int selectedDay;
  final ValueChanged<int> onDaySelected;
  final bool isLoading;
  final String? emptyMessage;
  final SemesterConfig? semester;

  /// Attendance sheets keyed by `SessionAttendance.keyOf(sessionId, date)`.
  /// Only passed by lecturer views; student views leave it null.
  final Map<String, SessionAttendance>? attendance;

  /// Current time used to evaluate the "Điểm danh buổi này" window.
  final DateTime? now;

  /// Called when the lecturer taps "Điểm danh buổi này" on an open session.
  final void Function(ScheduleSession session, DateTime date)?
  onAttendanceTap;

  const ScheduleTimetable({
    super.key,
    required this.sessions,
    required this.selectedDay,
    required this.onDaySelected,
    this.isLoading = false,
    this.emptyMessage,
    this.semester,
    this.attendance,
    this.now,
    this.onAttendanceTap,
  });

  @override
  State<ScheduleTimetable> createState() => _ScheduleTimetableState();
}

class _ScheduleTimetableState extends State<ScheduleTimetable> {
  static const double _axisWidth = 44;
  static const double _colWidth = 132;
  static const double _slotHeight = 48;
  static const double _headerHeight = 44;

  late int _selectedWeek;
  bool _weekMode = false;

  SemesterConfig get _semester => widget.semester ?? SemesterConfig.fallback;

  @override
  void initState() {
    super.initState();
    _selectedWeek = _semester.currentWeekNumber();
  }

  @override
  void didUpdateWidget(covariant ScheduleTimetable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSem = oldWidget.semester ?? SemesterConfig.fallback;
    final newSem = _semester;
    if (oldSem.hocKy != newSem.hocKy ||
        oldSem.namHoc != newSem.namHoc ||
        oldSem.startDate != newSem.startDate ||
        oldSem.totalWeeks != newSem.totalWeeks) {
      _selectedWeek = newSem.currentWeekNumber();
    }
  }

  bool get _isVi => (Get.locale?.languageCode ?? 'en') == 'vi';

  String _dayShort(int thu) {
    if (_isVi) return Timetable.weekdayShort(thu);
    const names = {
      2: 'Mon',
      3: 'Tue',
      4: 'Wed',
      5: 'Thu',
      6: 'Fri',
      7: 'Sat',
      8: 'Sun',
    };
    return names[thu] ?? '';
  }

  String _dayLabel(int thu) {
    if (_isVi) return Timetable.weekdayLabel(thu);
    const names = {
      2: 'Monday',
      3: 'Tuesday',
      4: 'Wednesday',
      5: 'Thursday',
      6: 'Friday',
      7: 'Saturday',
      8: 'Sunday',
    };
    return names[thu] ?? '';
  }

  String _buoiLabel(String buoi) {
    switch (buoi) {
      case 'morning':
        return 'morning'.tr;
      case 'afternoon':
        return 'afternoon'.tr;
      default:
        return 'evening'.tr;
    }
  }

  Color _buoiColor(String buoi) {
    switch (buoi) {
      case 'morning':
        return Colors.blue;
      case 'afternoon':
        return Colors.orange;
      default:
        return Colors.deepPurple;
    }
  }

  IconData _buoiIcon(String buoi) {
    switch (buoi) {
      case 'morning':
        return Icons.wb_twilight;
      case 'afternoon':
        return Icons.wb_sunny_outlined;
      default:
        return Icons.nights_stay_outlined;
    }
  }

  String _ddmm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  String _weekRangeText(int week) {
    final start = _semester.weekStartDate(week);
    final end = start.add(const Duration(days: 6));
    return '${_ddmm(start)} – ${_ddmm(end)}';
  }

  List<ScheduleSession> get _weekSessions =>
      widget.sessions.where((s) => s.isActiveInWeek(_selectedWeek)).toList();

  bool get _showAttendance => widget.onAttendanceTap != null;

  DateTime get _now => widget.now ?? DateTime.now();

  /// Calendar date of [s] in the currently selected week.
  DateTime? _dateOf(ScheduleSession s) => _semester.datesOfWeek(_selectedWeek)[s.thu];

  SessionAttendance? _attendanceOf(ScheduleSession s, DateTime? date) {
    if (widget.attendance == null || date == null) return null;
    return widget.attendance![
        SessionAttendance.keyOf(s.id, SessionAttendance.dateKey(date))];
  }

  String _hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// "Đã điểm danh / Chưa điểm danh" pill shown on each session for lecturers.
  Widget? _attendancePill(ScheduleSession s, DateTime? date) {
    if (!_showAttendance || date == null) return null;
    final att = _attendanceOf(s, date);
    final attended = att != null;
    final color = attended ? Colors.green.shade700 : Colors.orange.shade800;
    final label = attended
        ? (att.count > 0
              ? 'sessionAttendedWithCount'.trArgs(['${att.count}'])
              : 'sessionAttended'.tr)
        : 'sessionNotAttended'.tr;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            attended ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// "Điểm danh buổi này" action. Enabled only on the teaching day, from
  /// [SessionAttendanceWindow.earlyMinutes] before the first period until
  /// [SessionAttendanceWindow.lateMinutes] after the last period.
  Widget? _attendanceFooter(
    BuildContext context,
    ScheduleSession s,
    DateTime? date, {
    bool closeSheet = false,
  }) {
    if (!_showAttendance || date == null) return null;
    final status = SessionAttendanceWindow.status(s, date, _now);
    final open = status == SessionWindowStatus.open;
    String hint = '';
    switch (status) {
      case SessionWindowStatus.open:
        hint = '';
        break;
      case SessionWindowStatus.notYet:
        hint = 'sessionAttendanceOpensAt'.trArgs([
          '${_hhmm(SessionAttendanceWindow.opensAt(s, date))} · ${_ddmm(date)}',
        ]);
        break;
      case SessionWindowStatus.ended:
        hint = 'sessionAttendanceEnded'.tr;
        break;
      case SessionWindowStatus.wrongDay:
        hint = 'sessionAttendanceOnlyOnDay'.trArgs([_ddmm(date)]);
        break;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 38,
            child: open
                ? ElevatedButton.icon(
                    onPressed: () {
                      if (closeSheet) Navigator.pop(context);
                      widget.onAttendanceTap!(s, date);
                    },
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: Text('sessionAttendanceAction'.tr),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  )
                : OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.lock_clock, size: 18),
                    label: Text('sessionAttendanceAction'.tr),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
          ),
          if (hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                hint,
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ChoiceChip(
              label: Text('dayView'.tr),
              selected: !_weekMode,
              onSelected: (_) => setState(() => _weekMode = false),
              showCheckmark: false,
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text('weekView'.tr),
              selected: _weekMode,
              onSelected: (_) => setState(() => _weekMode = true),
              showCheckmark: false,
            ),
            const Spacer(),
            if (_selectedWeek != _semester.currentWeekNumber())
              TextButton(
                onPressed: () => setState(
                  () => _selectedWeek = _semester.currentWeekNumber(),
                ),
                child: Text('thisWeek'.tr),
              ),
          ],
        ),
        const SizedBox(height: 4),
        _buildWeekNavigator(),
        const SizedBox(height: 10),
        if (widget.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (widget.sessions.isEmpty)
          _emptyState(widget.emptyMessage ?? 'noScheduleData'.tr)
        else if (_weekMode)
          _buildWeekGrid(theme)
        else
          _buildDayView(theme),
      ],
    );
  }

  Widget _buildWeekNavigator() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'previousWeek'.tr,
          icon: const Icon(Icons.chevron_left),
          onPressed:
              _selectedWeek > 1
                  ? () => setState(() => _selectedWeek -= 1)
                  : null,
        ),
        Column(
          children: [
            Text(
              '${'weekView'.tr} $_selectedWeek',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            Text(
              _weekRangeText(_selectedWeek),
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        IconButton(
          tooltip: 'nextWeek'.tr,
          icon: const Icon(Icons.chevron_right),
          onPressed:
              _selectedWeek < _semester.totalWeeks
                  ? () => setState(() => _selectedWeek += 1)
                  : null,
        ),
      ],
    );
  }

  Widget _emptyState(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildDayView(ColorScheme theme) {
    final weekDates = _semester.datesOfWeek(_selectedWeek);
    final daySessions =
        _weekSessions.where((s) => s.thu == widget.selectedDay).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'chooseDay'.tr,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 64,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: Timetable.weekdays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final thu = Timetable.weekdays[index];
              final date = weekDates[thu];
              final selected = thu == widget.selectedDay;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onDaySelected(thu),
                child: Container(
                  width: 62,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selected ? Colors.blue : theme.onSecondary,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? Colors.blue : Colors.grey.shade300,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _dayShort(thu),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: selected ? Colors.white : theme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        date == null ? '' : _ddmm(date),
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              selected
                                  ? Colors.white70
                                  : theme.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        if (daySessions.isEmpty)
          _emptyState('noScheduleToday'.tr)
        else ...[
          Text(
            '${_dayLabel(widget.selectedDay)} · ${daySessions.length}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final session in daySessions)
            _SessionCard(
              session: session,
              color: _buoiColor(session.buoi),
              buoiLabel: _buoiLabel(session.buoi),
              icon: _buoiIcon(session.buoi),
              theme: theme,
              statusPill: _attendancePill(session, _dateOf(session)),
              footer: _attendanceFooter(context, session, _dateOf(session)),
              onTap: () => _showSessionDetails(context, session),
            ),
        ],
      ],
    );
  }

  Widget _buildWeekGrid(ColorScheme theme) {
    final weekSessions = _weekSessions;
    if (weekSessions.isEmpty) {
      return _emptyState('noScheduleWeek'.tr);
    }

    final weekDates = _semester.datesOfWeek(_selectedWeek);
    final bodyHeight = Timetable.slots.length * _slotHeight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${'weekView'.tr} $_selectedWeek · ${weekSessions.length}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(width: _axisWidth, height: _headerHeight),
                  for (final thu in Timetable.weekdays)
                    Container(
                      width: _colWidth,
                      height: _headerHeight,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color:
                            thu == Timetable.todayWeekday()
                                ? Colors.blue.withValues(alpha: 0.12)
                                : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _dayShort(thu),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color:
                                  thu == Timetable.todayWeekday()
                                      ? Colors.blue
                                      : theme.onSurface,
                            ),
                          ),
                          Text(
                            weekDates[thu] == null ? '' : _ddmm(weekDates[thu]!),
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _axisWidth,
                    height: bodyHeight,
                    child: Column(
                      children: [
                        for (final slot in Timetable.slots)
                          SizedBox(
                            height: _slotHeight,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${slot.period}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: _buoiColor(slot.session),
                                  ),
                                ),
                                Text(
                                  slot.start,
                                  style: const TextStyle(
                                    fontSize: 8.5,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final thu in Timetable.weekdays)
                    SizedBox(
                      width: _colWidth,
                      height: bodyHeight,
                      child: _buildDayColumn(
                        context,
                        thu,
                        weekSessions.where((s) => s.thu == thu).toList(),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDayColumn(
    BuildContext context,
    int thu,
    List<ScheduleSession> daySessions,
  ) {
    return Stack(
      children: [
        for (final s in daySessions)
          Positioned(
            top: (s.tietBatDau - 1) * _slotHeight + 2,
            left: 3,
            right: 3,
            height: (s.tietKetThuc - s.tietBatDau + 1) * _slotHeight - 4,
            child: _buildGridCard(context, s),
          ),
      ],
    );
  }

  Widget _buildGridCard(BuildContext context, ScheduleSession s) {
    final color = _buoiColor(s.buoi);
    final compact = s.tietKetThuc == s.tietBatDau;
    final date = _dateOf(s);
    final attended = _attendanceOf(s, date) != null;
    final openNow =
        _showAttendance &&
        date != null &&
        SessionAttendanceWindow.isOpen(s, date, _now);
    return GestureDetector(
      onTap: () => _showSessionDetails(context, s),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    s.tenMon,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 10 : 10.5,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                if (attended)
                  Icon(
                    Icons.check_circle,
                    size: 12,
                    color: Colors.green.shade600,
                  )
                else if (openNow)
                  Icon(
                    Icons.qr_code_2,
                    size: 12,
                    color: Colors.orange.shade700,
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'T${s.tietBatDau}'
              '${s.tietKetThuc != s.tietBatDau ? '-${s.tietKetThuc}' : ''} · ${s.phongHoc}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSessionDetails(BuildContext context, ScheduleSession s) {
    final theme = Theme.of(context).colorScheme;
    final color = _buoiColor(s.buoi);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.tenMon,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  _pill(_buoiLabel(s.buoi), color),
                  _pill('${s.tietLabel} · ${s.thoiGianLabel}', color),
                ],
              ),
              const SizedBox(height: 12),
              _detailRow(Icons.meeting_room_outlined, 'roomLabel'.tr, s.phongHoc),
              if (s.giangVien.isNotEmpty)
                _detailRow(Icons.person_outline, 'lecturerLabel'.tr, s.giangVien),
              if (s.maLop.isNotEmpty)
                _detailRow(
                  Icons.groups_outlined,
                  'classLabel'.tr,
                  [
                    s.maLop,
                    if (s.nhom.isNotEmpty) 'groupLabel'.trArgs([s.nhom]),
                    if (s.maLHP.isNotEmpty) s.maLHP,
                  ].join(' · '),
                ),
              _detailRow(
                Icons.date_range_outlined,
                'weekLabel'.tr,
                '${s.tuanLabel} · ${s.hocKy} ${s.namHoc}',
              ),
              if (s.stc > 0)
                _detailRow(
                  Icons.school_outlined,
                  'creditsLabel'.tr,
                  '${s.stc}',
                ),
              if (_showAttendance && _dateOf(s) != null) ...[
                const Divider(height: 22),
                Row(
                  children: [
                    Text(
                      'attendanceStatusLabel'.tr,
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                    const SizedBox(width: 10),
                    _attendancePill(s, _dateOf(s))!,
                  ],
                ),
                _attendanceFooter(
                  context,
                  s,
                  _dateOf(s),
                  closeSheet: true,
                )!,
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'cancel'.tr,
                    style: TextStyle(color: theme.onSurface),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[600]),
          const SizedBox(width: 8),
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  final ScheduleSession session;
  final Color color;
  final String buoiLabel;
  final IconData icon;
  final ColorScheme theme;
  final VoidCallback? onTap;
  final Widget? statusPill;
  final Widget? footer;

  const _SessionCard({
    required this.session,
    required this.color,
    required this.buoiLabel,
    required this.icon,
    required this.theme,
    this.onTap,
    this.statusPill,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: theme.onSecondary,
      elevation: 1,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.25)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Icon(icon, color: color, size: 20),
                    const SizedBox(height: 4),
                    Text(
                      'T${session.tietBatDau}'
                      '${session.tietKetThuc != session.tietBatDau ? '-${session.tietKetThuc}' : ''}',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            session.tenMon,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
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
                            buoiLabel,
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (statusPill != null) ...[
                          const SizedBox(width: 6),
                          statusPill!,
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${session.tietLabel} · ${session.thoiGianLabel}',
                      style: TextStyle(
                        color: theme.onSurface.withValues(alpha: 0.8),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    _row(Icons.meeting_room_outlined, session.phongHoc),
                    if (session.giangVien.isNotEmpty)
                      _row(Icons.person_outline, session.giangVien),
                    _row(
                      Icons.groups_outlined,
                      [
                        if (session.maLop.isNotEmpty) session.maLop,
                        if (session.nhom.isNotEmpty)
                          'groupLabel'.trArgs([session.nhom]),
                        if (session.maLHP.isNotEmpty) session.maLHP,
                      ].join(' · '),
                    ),
                    _row(
                      Icons.date_range_outlined,
                      '${session.tuanLabel} · ${session.hocKy} ${session.namHoc}',
                    ),
                    if (footer != null) footer!,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: Colors.grey[600]),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                color: theme.onSurface.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
