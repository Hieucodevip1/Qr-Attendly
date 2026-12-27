/// An independent class is its own academic scope, not a verified school.
bool isIndependentClassId(String id)=>RegExp(r'^self-[a-f0-9]{32}$').hasMatch(id);

/// The isolated personal demo is an official-role workspace with a fixed
/// academic calendar, not an independent class.
bool isPersonalDemoSchoolId(String id)=>['demo-personal-school','demo-k46-school'].contains(id);
bool hasFixedTermCalendar(String id)=>isIndependentClassId(id)||isPersonalDemoSchoolId(id);

class IndependentTerm {
  final String title,schoolName,courseCode,sectionCode,academicYear,semester;
  final DateTime startAt,endAt;
  final int weeks;
  const IndependentTerm({required this.title,required this.schoolName,required this.courseCode,
    required this.sectionCode,required this.academicYear,required this.semester,
    required this.startAt,required this.endAt,required this.weeks});

  bool get archived=>!DateTime.now().isBefore(endAt);
  int weekAt(DateTime now)=>(now.difference(startAt).inDays/7).floor().clamp(0,weeks-1).toInt();
  int get currentWeek=>weekAt(DateTime.now());

  static IndependentTerm? tryFromMap(Map<String,dynamic> data){
    final title=data['className'],school=data['schoolName'],course=data['courseCode'],section=data['sectionCode'],
      year=data['academicYear'],semester=data['semester'],weeks=data['termWeeks'];
    final start=DateTime.tryParse(data['termStartAt']?.toString()??'');
    final end=DateTime.tryParse(data['termEndAt']?.toString()??'');
    if(title is! String||title.trim().isEmpty||school is! String||course is! String||section is! String||
      year is! String||semester is! String||weeks is! int||weeks<1||weeks>24||
      start==null||end==null||!start.isUtc||!end.isUtc||end.difference(start)!=Duration(days:weeks*7))return null;
    return IndependentTerm(title:title,schoolName:school,courseCode:course,sectionCode:section,academicYear:year,
      semester:semester,startAt:start,endAt:end,weeks:weeks);
  }
}
