import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/IndependentTerm.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';

void main(){
  final id='self-${List.filled(32,'a').join()}';
  final grant=<String,dynamic>{
    'schoolId':id,'role':'lecturer','status':'active','kind':'independent',
    'className':'Java','schoolName':'University','courseCode':'CS1','sectionCode':'A',
    'academicYear':'2026-2027','semester':'2','termWeeks':20,
    'termStartAt':'2027-01-03T17:00:00.000Z','termEndAt':'2027-05-23T17:00:00.000Z',
  };
  test('valid term grant is independent and previous weeks remain selectable',(){
    final m=SchoolMembership.tryFromMap('lecturer__$id',grant)!;
    expect(m.independent,true);
    expect(m.independentTerm!.weekAt(DateTime.utc(2030)),19);
    expect(m.independentTerm!.weekAt(DateTime.utc(2026)),0);
    expect(m.independentTerm!.weekAt(DateTime.utc(2027,1,11)),1);
  });
  test('scope marker and term metadata are required, never treat an unrelated school as independent',(){
    expect(SchoolMembership.tryFromMap('lecturer__$id',{...grant,'kind':'official'}),isNull);
    expect(SchoolMembership.tryFromMap('lecturer__$id',{...grant,'termWeeks':25}),isNull);
    expect(SchoolMembership.tryFromMap('lecturer__actual',{...grant,'schoolId':'actual'}),isNull);
    expect(isIndependentClassId('actual'),false);
  });
  test('personal demo remains a school workspace with selectable fixed-term history',(){
    const id='demo-personal-school';
    final demo=<String,dynamic>{
      'schoolId':id,'role':'student','status':'active','kind':'personal_demo',
      'className':'Demo University','schoolName':'Demo University','courseCode':'','sectionCode':'',
      'academicYear':'2026-2027','semester':'HK01','termWeeks':19,
      'termStartAt':'2026-08-23T17:00:00.000Z','termEndAt':'2027-01-03T17:00:00.000Z',
    };
    final m=SchoolMembership.tryFromMap('student__$id',demo)!;
    expect(m.independent,false);
    expect(m.independentTerm,isNull);
    expect(m.academicTerm!.weeks,19);
    expect(m.academicTerm!.weekAt(DateTime.utc(2026,12,27)),17);
    expect(m.academicTerm!.weekAt(DateTime.utc(2030)),18);
    expect(hasFixedTermCalendar(id),true);
    expect(isIndependentClassId(id),false);
    expect(SchoolMembership.tryFromMap('student__$id',{...demo,'termWeeks':25}),isNull);
    expect(SchoolMembership.tryFromMap('student__actual',{...demo,'schoolId':'actual'}),isNull);
  });
  test('multi-cohort demo remains an official school with a fixed nineteen-week calendar',(){
    const school='demo-k46-school';
    final m=SchoolMembership.tryFromMap('student__'+school,<String,dynamic>{
      'schoolId':school,'role':'student','status':'active','kind':'personal_demo',
      'className':'Synthetic School','schoolName':'Synthetic School','courseCode':'','sectionCode':'',
      'academicYear':'2026-2027','semester':'HK01','termWeeks':19,
      'termStartAt':'2026-08-23T17:00:00.000Z','termEndAt':'2027-01-03T17:00:00.000Z',
    })!;
    expect(m.independent,isFalse);
    expect(m.academicTerm!.weeks,19);
    expect(hasFixedTermCalendar(school),isTrue);
  });
  test('term week metadata is parsed and out-of-bounds values fail closed',(){
    final raw={'schoolId':id,'role':'lecturer','source':'manual','items':[],
      'termWeeks':20,'termWeek':19,'currentTermWeek':19,'archived':true};
    final result=ApiSchedule.fromJson(raw,expectedSchool:id,expectedRole:'lecturer');
    expect(result.archived,true);
    expect(result.termWeek,19);
    expect(()=>ApiSchedule.fromJson({...raw,'termWeek':20},expectedSchool:id,expectedRole:'lecturer'),throwsFormatException);
  });
}
