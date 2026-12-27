'use strict';
function syntheticBundle(){
 const school={name:'Synthetic School',demoSchoolId:'demo-k46-school',academicYear:'2026-2027',semester:'HK01',termStart:'2026-08-24',termWeeks:19,timeZone:'Asia/Ho_Chi_Minh'};
 const classes=[{classCode:'SYN-A',major:'Example'}];
 const accounts=[
  {id:'k46-demo-student',name:'Synthetic Student',role:'student',identifier:'9000000001',initialPassword:'9000000001',authEmail:'synthetic-student@example.test',mustChangePassword:true,profile:{classCode:'SYN-A'}},
  {id:'k46-demo-teacher',name:'Synthetic Teacher',role:'lecturer',identifier:'9000000002',initialPassword:'SyntheticTeacher123!',authEmail:'synthetic-teacher@example.test',mustChangePassword:true},
  {id:'k46-demo-rep',name:'Synthetic Representative',role:'school_admin',identifier:'synthetic-rep@example.test',initialPassword:'SyntheticRep123!',authEmail:'synthetic-rep@example.test',mustChangePassword:true},
  {id:'k46-demo-platform',name:'Synthetic Admin',role:'platform_admin',identifier:'synthetic-admin@example.test',initialPassword:'SyntheticAdmin123!',authEmail:'synthetic-admin@example.test',mustChangePassword:true},
 ];
 const course=(sectionCode,scheduleStatus='has_schedule')=>({sectionCode,courseCode:sectionCode,title:'Course '+sectionCode,
    classCode:'SYN-A',lecturerName:'Synthetic Teacher',lecturerId:'k46-demo-teacher',credits:3,scheduleStatus});
 const courses=[course('SYN1'),course('SYN2'),course('SYN3','pending_missing_time')];
 const session=(id,c,startAt,endAt,status)=>({sessionId:id,sectionCode:c.sectionCode,courseCode:c.courseCode,title:c.title,lecturerName:c.lecturerName,
   lecturerId:c.lecturerId,credits:3,room:'R1',startAt,endAt,periodStart:1,periodEnd:2,academicWeek:2,
   classCodes:['SYN-A'],studentIds:['k46-demo-student'],importStatus:status});
 const sessions=[
  session('s1',courses[0],'2026-08-31T07:00:00+07:00','2026-08-31T08:40:00+07:00','pending_review'),
  session('s2',courses[1],'2026-08-31T07:30:00+07:00','2026-08-31T09:00:00+07:00','pending_review'),
  session('s3',courses[0],'2026-09-01T07:00:00+07:00','2026-09-01T08:40:00+07:00','ready')
 ];
 return {schema:'qr-attendly.private-demo-staging',version:2,localOnly:true,school,classes,accounts,courses,sessions};
}
module.exports={syntheticBundle};
