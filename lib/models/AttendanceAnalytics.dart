import 'dart:convert';
import 'package:qr_attendly/models/AttendanceRecord.dart';

String _bounded(Object? value,int max,{bool empty=false}){
  if(value is! String||value.length>max||(!empty&&value.isEmpty))throw const FormatException('Invalid analytics text.');
  return value;
}
int _integer(Object? value,{int max=9007199254740991}){
  if(value is! int||value<0||value>max)throw const FormatException('Invalid analytics count.');
  return value;
}
Map<String,dynamic> _map(Object? value){
  if(value is! Map<String,dynamic>)throw const FormatException('Invalid analytics object.');
  return value;
}
Map<String,int> _counts(Object? raw){
  final obj=_map(raw);
  return {for(final key in AttendanceRecord.statuses)key:_integer(obj[key])};
}
Map<String,int> emptyAnalyticsCounts()=>{for(final k in AttendanceRecord.statuses)k:0};
void _add(Map<String,int> target,Map<String,int> source){
  for(final key in AttendanceRecord.statuses){target[key]=target[key]!+source[key]!;}
}
bool _sameCounts(Map<String,int> a,Map<String,int> b)=>AttendanceRecord.statuses.every((k)=>a[k]==b[k]);

class AnalyticsTerm{
  final String semester,academicYear;
  final int? legacyYear;
  const AnalyticsTerm({required this.semester,required this.academicYear,this.legacyYear});
  factory AnalyticsTerm.fromJson(Map<String,dynamic> json){
    final term=_bounded(json['semester'],80),year=_bounded(json['academicYear'],30,empty:true);
    final legacy=json['legacyYear'];
    if(year.isEmpty?(legacy is! int||legacy<2000||legacy>2100):legacy!=null)
      throw const FormatException('Invalid academic year.');
    return AnalyticsTerm(semester:term,academicYear:year,legacyYear:legacy as int?);
  }
  String get key=>jsonEncode([academicYear,semester,legacyYear]);
  Map<String,dynamic> toJson()=>{'semester':semester,'academicYear':academicYear,'legacyYear':legacyYear};
}

class AnalyticsTotals{
  final Map<String,int> counts;
  int lessons,cancelled,makeups,unavailable;
  AnalyticsTotals({Map<String,int>? counts,this.lessons=0,this.cancelled=0,this.makeups=0,this.unavailable=0})
    :counts=counts==null?emptyAnalyticsCounts():Map.of(counts);
  factory AnalyticsTotals.fromJson(Map<String,dynamic> json){
    final total=AnalyticsTotals(counts:_counts(json['counts']),lessons:_integer(json['lessons']),
      cancelled:_integer(json['cancelled']),makeups:_integer(json['makeups']),unavailable:_integer(json['unavailable']));
    if(total.makeups>total.lessons||total.unavailable>total.lessons||
      total.counts.values.fold<int>(0,(a,b)=>a+b)>120*total.lessons)
      throw const FormatException('Invalid analytics totals.');
    return total;
  }
  int get counted=>counts['present']!+counts['late']!+counts['absent']!;
  int? get rate=>unavailable>0?null:attendanceRate(counts);
  void add(AnalyticsTotals other){
    _add(counts,other.counts);lessons+=other.lessons;cancelled+=other.cancelled;
    makeups+=other.makeups;unavailable+=other.unavailable;
  }
  bool equals(AnalyticsTotals other)=>lessons==other.lessons&&cancelled==other.cancelled&&
    makeups==other.makeups&&unavailable==other.unavailable&&_sameCounts(counts,other.counts);
  bool warning(int percent,int minimum)=>rate!=null&&counted>=minimum&&rate!<percent;
}
class AnalyticsStudent{
  final String uid;
  String name;
  final Map<String,int> counts;
  AnalyticsStudent({required this.uid,required this.name,required this.counts});
  factory AnalyticsStudent.fromJson(Map<String,dynamic> data){
    final uid=_bounded(data['uid'],128);
    if(!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(uid))throw const FormatException('Invalid analytics student.');
    return AnalyticsStudent(uid:uid,name:_bounded(data['name'],160,empty:true),counts:_counts(data['counts']));
  }
  int get counted=>counts['present']!+counts['late']!+counts['absent']!;
  int? get rate=>attendanceRate(counts);
  void add(AnalyticsStudent row){
    _add(counts,row.counts);if(row.name.isNotEmpty)name=row.name;
  }
}
class AnalyticsGroup{
  final String groupId,courseCode,sectionCode,title,occurrenceId;
  final AnalyticsTotals totals;
  final Map<String,AnalyticsStudent> students;
  AnalyticsGroup({required this.groupId,required this.courseCode,required this.sectionCode,
    required this.title,required this.occurrenceId,required this.totals,required this.students});
  factory AnalyticsGroup.fromJson(Map<String,dynamic> json,String role){
    final totals=AnalyticsTotals.fromJson(json),students=<String,AnalyticsStudent>{};
    final raw=json['students'];
    if(role=='lecturer'){
      if(raw is! List||raw.length>480)throw const FormatException('Invalid report roster.');
      for(final item in raw){
        final row=AnalyticsStudent.fromJson(_map(item));
        if(students.containsKey(row.uid))throw const FormatException('Duplicate student.');
        students[row.uid]=row;
      }
      final sum=emptyAnalyticsCounts();
      for(final student in students.values){_add(sum,student.counts);}
      if(!_sameCounts(sum,totals.counts))throw const FormatException('Report roster does not match totals.');
    }else if(json.containsKey('students')){throw const FormatException('Unexpected private roster.');}
    if(role=='student'&&totals.counts.values.fold<int>(0,(a,b)=>a+b)!=totals.lessons-totals.unavailable)
      throw const FormatException('Incorrect student lesson count.');
    return AnalyticsGroup(groupId:_bounded(json['groupId'],400),courseCode:_bounded(json['courseCode'],80,empty:true),
      sectionCode:_bounded(json['sectionCode'],80,empty:true),title:_bounded(json['title'],180,empty:true),
      occurrenceId:_bounded(json['occurrenceId'],80,empty:true),totals:totals,students:students);
  }
  void add(AnalyticsGroup other){
    if(groupId!=other.groupId||courseCode!=other.courseCode||sectionCode!=other.sectionCode||occurrenceId!=other.occurrenceId)
      throw const FormatException('Analytics group changed.');
    totals.add(other.totals);
    for(final row in other.students.values){
      final old=students[row.uid];
      if(old==null){students[row.uid]=row;}else{old.add(row);}
    }
  }
}

String? _cursor(Object? value){
  if(value==null)return null;
  if(value is! String||!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$').hasMatch(value))
    throw const FormatException('Invalid report cursor.');
  return value;
}
class AnalyticsMeta{
  final String source,version;
  final int warningPercent,minCounted;
  final DateTime generatedAt;
  const AnalyticsMeta({required this.source,required this.version,required this.warningPercent,required this.minCounted,
    required this.generatedAt});
  factory AnalyticsMeta.fromJson(Map<String,dynamic> json,String schoolId,String role){
    final src=json['source'],version=json['version'],warning=json['warningPercent'],min=json['minCounted'];
    if(json['schoolId']!=schoolId||json['role']!=role||!['demo','manual','unconfigured'].contains(src)||
      version is! String||!RegExp(r'^[0-9:]{1,150}$').hasMatch(version)||
      warning is! int||warning<50||warning>100||min is! int||min<1||min>50)
      throw const FormatException('Invalid report scope.');
    return AnalyticsMeta(source:src as String,version:version,warningPercent:warning,minCounted:min,
      generatedAt:recordDate(json['generatedAt']));
  }
}
class AnalyticsCatalog{
  final AnalyticsMeta meta;
  final List<AnalyticsTerm> terms;
  final String? nextCursor;
  const AnalyticsCatalog({required this.meta,required this.terms,this.nextCursor});
  factory AnalyticsCatalog.fromJson(Map<String,dynamic> json,String schoolId,String role){
    final meta=AnalyticsMeta.fromJson(json,schoolId,role);
    final terms=recordItems(json['terms'],150).map(AnalyticsTerm.fromJson).toList(growable:false);
    if(terms.map((t)=>t.key).toSet().length!=terms.length)throw const FormatException('Duplicate term.');
    return AnalyticsCatalog(meta:meta,terms:terms,nextCursor:_cursor(json['nextCursor']));
  }
}
class AnalyticsPage{
  final AnalyticsMeta meta;
  final AnalyticsTerm term;
  final List<AnalyticsGroup> groups;
  final AnalyticsTotals totals;
  final int scanned;
  final String? nextCursor;
  const AnalyticsPage({required this.meta,required this.term,required this.groups,required this.totals,
    required this.scanned,this.nextCursor});
  factory AnalyticsPage.fromJson(Map<String,dynamic> json,String schoolId,String role,AnalyticsTerm expected){
    final meta=AnalyticsMeta.fromJson(json,schoolId,role),term=AnalyticsTerm.fromJson(_map(json['term']));
    if(term.key!=expected.key)throw const FormatException('Wrong term.');
    final limit=role=='student'?16:4;
    final groups=recordItems(json['groups'],limit).map((g)=>AnalyticsGroup.fromJson(g,role)).toList(growable:false);
    final sum=AnalyticsTotals(),totals=AnalyticsTotals.fromJson(_map(json['totals']));
    for(final group in groups){sum.add(group.totals);}
    final scanned=_integer(json['scanned'],max:limit),cursor=_cursor(json['nextCursor']);
    if(groups.map((g)=>g.groupId).toSet().length!=groups.length||!sum.equals(totals)||
      totals.lessons+totals.cancelled>scanned||(cursor!=null&&scanned==0))
      throw const FormatException('Invalid report page.');
    return AnalyticsPage(meta:meta,term:term,groups:groups,totals:totals,scanned:scanned,nextCursor:cursor);
  }
}

/// Accumulate each authenticated page once; do not show a final rate or export
/// until the full selection is loaded. Any changed timetable invalidates it.
class AnalyticsReport{
  final AnalyticsTerm term;
  final AnalyticsTotals totals=AnalyticsTotals();
  final Map<String,AnalyticsGroup> groups={};
  final Set<String> _cursors={};
  AnalyticsMeta? meta;
  String? nextCursor;
  int scanned=0;
  bool started=false,invalidated=false;
  bool get complete=>started&&!invalidated&&nextCursor==null;
  AnalyticsReport(this.term);
  void append(AnalyticsPage page,{String? requestedCursor}){
    if(invalidated||complete||term.key!=page.term.key||requestedCursor!=nextCursor||
      (meta!=null&&(meta!.version!=page.meta.version||meta!.source!=page.meta.source))||
      (page.nextCursor!=null&&(_cursors.contains(page.nextCursor)||page.nextCursor==requestedCursor)))
      throw const FormatException('Stale or duplicate report page.');
    for(final group in page.groups){
      final old=groups[group.groupId];
      if(old==null){groups[group.groupId]=group;}else{old.add(group);}
    }
    totals.add(page.totals);scanned+=page.scanned;started=true;meta=page.meta;
    nextCursor=page.nextCursor;if(nextCursor!=null)_cursors.add(nextCursor!);
  }
}
class PlatformAnalytics{
  final DateTime from,to;
  final Map<String,int> counts;
  const PlatformAnalytics({required this.from,required this.to,required this.counts});
  factory PlatformAnalytics.fromJson(Map<String,dynamic> data){
    if(data['scope']!='platform')throw const FormatException('Wrong platform scope.');
    final from=recordDate(data['from']),to=recordDate(data['to']);
    if(!to.isAfter(from))throw const FormatException('Invalid analytics time interval.');
    return PlatformAnalytics(from:from,to:to,counts:{
      for(final key in ['registeredSchools','activeSchools','scheduledOccurrences','qrRounds','lessonChanges'])key:_integer(data[key])});
  }
}
