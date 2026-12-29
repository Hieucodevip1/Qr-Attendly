/// Private, device-local draft. It never represents a school lesson, class
/// membership, attendance session or server-issued permission.
class PersonalScheduleDraft {
  final String id, title, room;
  final DateTime date;
  final int startMinute, endMinute;

  const PersonalScheduleDraft({
    required this.id, required this.title, required this.room,
    required this.date, required this.startMinute, required this.endMinute,
  });

  static String storageKey(String uid) => 'personal.schedule.drafts.v1.$uid';

  static bool validTimes(int start, int end) => start >= 0 && end < 1440 && start < end;

  Map<String, dynamic> toMap() => {
    'id': id, 'title': title, 'room': room,
    'date': DateTime(date.year, date.month, date.day).toIso8601String(),
    'start': startMinute, 'end': endMinute,
  };

  static PersonalScheduleDraft? tryFromMap(Map data) {
    final id = data['id'], title = data['title'], room = data['room'];
    final date = DateTime.tryParse(data['date']?.toString() ?? '');
    final start = data['start'], end = data['end'];
    if (id is! String || id.isEmpty || title is! String || title.trim().isEmpty ||
        title.length > 120 || room is! String || room.length > 80 ||
        date == null || date.isUtc || start is! int || end is! int ||
        !validTimes(start, end)) return null;
    return PersonalScheduleDraft(id: id, title: title, room: room,
      date: DateTime(date.year, date.month, date.day), startMinute: start, endMinute: end);
  }

  bool overlaps(PersonalScheduleDraft other) => id != other.id &&
      date.year == other.date.year && date.month == other.date.month &&
      date.day == other.date.day && startMinute < other.endMinute &&
      other.startMinute < endMinute;
}
