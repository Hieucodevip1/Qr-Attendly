import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';

enum SessionWindowStatus {
  /// Attendance can be opened right now.
  open,

  /// Today is the teaching day but the window has not opened yet.
  notYet,

  /// The window has already closed.
  ended,

  /// The session date is not today.
  wrongDay,
}

/// Time window in which a lecturer may open attendance for one session.
///
/// Attendance is only allowed on the teaching day, from [earlyMinutes] before
/// the first period starts until [lateMinutes] after the last period ends.
class SessionAttendanceWindow {
  static const int earlyMinutes = 15;
  static const int lateMinutes = 15;

  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? parseDate(String raw) {
    final parts = raw.trim().split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  static DateTime _atTime(DateTime date, String hhmm) {
    final parts = hhmm.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final m =
        parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  static DateTime sessionStart(ScheduleSession s, DateTime date) =>
      _atTime(date, s.gioBatDau);

  static DateTime sessionEnd(ScheduleSession s, DateTime date) =>
      _atTime(date, s.gioKetThuc);

  static DateTime opensAt(ScheduleSession s, DateTime date) =>
      sessionStart(s, date).subtract(const Duration(minutes: earlyMinutes));

  static DateTime closesAt(ScheduleSession s, DateTime date) =>
      sessionEnd(s, date).add(const Duration(minutes: lateMinutes));

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static SessionWindowStatus status(
    ScheduleSession s,
    DateTime date,
    DateTime now,
  ) {
    if (!isSameDay(date, now)) return SessionWindowStatus.wrongDay;
    if (now.isBefore(opensAt(s, date))) return SessionWindowStatus.notYet;
    if (now.isAfter(closesAt(s, date))) return SessionWindowStatus.ended;
    return SessionWindowStatus.open;
  }

  static bool isOpen(ScheduleSession s, DateTime date, DateTime now) =>
      status(s, date, now) == SessionWindowStatus.open;

  /// The calendar date of [s] in [week] of [semester], or null when the
  /// weekday has no date in that week.
  static DateTime? dateInWeek(
    ScheduleSession s,
    SemesterConfig semester,
    int week,
  ) {
    return semester.datesOfWeek(week)[s.thu];
  }
}
