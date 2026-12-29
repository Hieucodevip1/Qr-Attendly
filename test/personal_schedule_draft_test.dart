import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/PersonalScheduleDraft.dart';

void main() {
  PersonalScheduleDraft draft(String id, int start, int end, {int day = 5}) =>
      PersonalScheduleDraft(id: id, title: 'Test', room: 'A1',
        date: DateTime(2027, 1, day), startMinute: start, endMinute: end);

  test('draft round-trip has no school, membership or attendance scope', () {
    final original = draft('1', 420, 520);
    final map = original.toMap();
    expect(map.keys, unorderedEquals(['id', 'title', 'room', 'date', 'start', 'end']));
    final saved = PersonalScheduleDraft.tryFromMap(map)!;
    expect(saved.title, 'Test');
    expect(saved.date, DateTime(2027, 1, 5));
    expect(saved.startMinute, 420);
    expect(saved.endMinute, 520);
  });

  test('storage keys isolate each signed-in account', () {
    expect(PersonalScheduleDraft.storageKey('a'), isNot(PersonalScheduleDraft.storageKey('b')));
  });

  test('malformed local records and invalid times are discarded', () {
    final map = draft('1', 420, 520).toMap();
    expect(PersonalScheduleDraft.tryFromMap({...map, 'end': 420}), isNull);
    expect(PersonalScheduleDraft.tryFromMap({...map, 'end': 1440}), isNull);
    expect(PersonalScheduleDraft.tryFromMap({...map, 'start': -1}), isNull);
    expect(PersonalScheduleDraft.tryFromMap({...map, 'title': '  '}), isNull);
    expect(PersonalScheduleDraft.tryFromMap({...map, 'date': 'invalid'}), isNull);
  });

  test('conflicts flag only overlapping drafts on the same day', () {
    final first = draft('1', 420, 520);
    expect(first.overlaps(draft('2', 500, 600)), isTrue);
    expect(first.overlaps(draft('2', 520, 600)), isFalse);
    expect(first.overlaps(draft('2', 430, 480, day: 6)), isFalse);
    expect(first.overlaps(first), isFalse);
  });
}
