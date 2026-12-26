/// QNU period table. Periods 1-5 are morning, 6-9 afternoon, 10-12 evening.
/// Times are derived from the official timetable printout.
class PeriodSlot {
  final int period;
  final String start;
  final String end;
  final String session; // morning | afternoon | evening

  const PeriodSlot({
    required this.period,
    required this.start,
    required this.end,
    required this.session,
  });
}

class Timetable {
  static const List<PeriodSlot> slots = [
    PeriodSlot(period: 1, start: '07:00', end: '07:50', session: 'morning'),
    PeriodSlot(period: 2, start: '07:50', end: '08:40', session: 'morning'),
    PeriodSlot(period: 3, start: '09:00', end: '09:50', session: 'morning'),
    PeriodSlot(period: 4, start: '09:50', end: '10:40', session: 'morning'),
    PeriodSlot(period: 5, start: '10:40', end: '11:30', session: 'morning'),
    PeriodSlot(period: 6, start: '13:00', end: '13:50', session: 'afternoon'),
    PeriodSlot(period: 7, start: '13:50', end: '14:40', session: 'afternoon'),
    PeriodSlot(period: 8, start: '15:00', end: '15:50', session: 'afternoon'),
    PeriodSlot(period: 9, start: '15:50', end: '16:40', session: 'afternoon'),
    PeriodSlot(period: 10, start: '18:00', end: '18:50', session: 'evening'),
    PeriodSlot(period: 11, start: '18:50', end: '19:40', session: 'evening'),
    PeriodSlot(period: 12, start: '19:40', end: '20:30', session: 'evening'),
  ];

  static PeriodSlot slotOf(int period) {
    final clamped = period.clamp(1, slots.length);
    return slots[clamped - 1];
  }

  static String startOf(int period) => slotOf(period).start;

  static String endOf(int period) => slotOf(period).end;

  static String sessionOf(int period) => slotOf(period).session;

  /// 2 = Monday ... 8 = Sunday (same convention as the school portal).
  static const List<int> weekdays = [2, 3, 4, 5, 6, 7, 8];

  static String weekdayLabel(int thu) {
    switch (thu) {
      case 2:
        return 'Thứ 2';
      case 3:
        return 'Thứ 3';
      case 4:
        return 'Thứ 4';
      case 5:
        return 'Thứ 5';
      case 6:
        return 'Thứ 6';
      case 7:
        return 'Thứ 7';
      case 8:
        return 'Chủ nhật';
      default:
        return '';
    }
  }

  static String weekdayShort(int thu) {
    switch (thu) {
      case 2:
        return 'T2';
      case 3:
        return 'T3';
      case 4:
        return 'T4';
      case 5:
        return 'T5';
      case 6:
        return 'T6';
      case 7:
        return 'T7';
      case 8:
        return 'CN';
      default:
        return '';
    }
  }

  /// Today's weekday in the 2..8 convention.
  static int todayWeekday() {
    final weekday = DateTime.now().weekday; // 1 = Monday ... 7 = Sunday
    return weekday + 1;
  }

  /// Week 1 of semester HK1 2026-2027 starts on Monday 24/08/2026.
  static final DateTime semesterStart = DateTime(2026, 8, 24);
  static const int totalWeeks = 19;

  static int weekNumberFor(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(semesterStart).inDays;
    if (diff < 0) return 1;
    return (diff ~/ 7 + 1).clamp(1, totalWeeks);
  }

  static int currentWeekNumber() => weekNumberFor(DateTime.now());

  static DateTime weekStartDate(int week) {
    final w = week.clamp(1, totalWeeks);
    return semesterStart.add(Duration(days: (w - 1) * 7));
  }

  /// Date of each weekday (2..8) in the given week.
  static Map<int, DateTime> datesOfWeek(int week) {
    final start = weekStartDate(week);
    return {
      for (var i = 0; i < 7; i++) i + 2: start.add(Duration(days: i)),
    };
  }

  /// Date of each weekday (2..8) in the current week, for the day chips.
  static Map<int, DateTime> currentWeekDates() =>
      datesOfWeek(currentWeekNumber());
}
