import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';

void main(){
  test('civil date jumps retain zero-based offsets across the new year',(){
    final monday=DateTime.utc(2026,12,28);
    expect(academicWeekOffsetForDay(monday,DateTime(2027,1,3),18),18);
    expect(academicWeekOffsetForDay(monday,DateTime(2027,1,4),18),19);
    expect(academicWeekOffsetForDay(monday,DateTime(2026,12,27),18),17);
    expect(academicWeekOffsetForDay(monday,DateTime(2026,12,14),0),-2);
  });
}
