import 'package:qr_attendly/models/AttendanceAnalytics.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

enum AcademicIntent { absent, excused, late, present, rate, summary, today, week, unsupported }

String academicNormalize(String input) {
  var text = input.toLowerCase();
  const accents = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  for (final entry in accents.entries) {
    text = text.replaceAll(RegExp('[${entry.value}]'), entry.key);
  }
  return text.replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
}

bool _phrase(String text, String phrase) => (' $text ').contains(' $phrase ');

// This phrase is resolved against the authenticated catalog by the page.
// A standalone service caller must not silently answer the selected term.
final academicPreviousTermPhrase=RegExp(r'\b(?:học k[ỳì] trước|k[ỳì] trước|hoc ky truoc|ky truoc|previous term|last semester)\b',caseSensitive:false);


/// A bounded intent parser, not generative AI. Unsupported questions stay
/// unsupported rather than guessing the user's intent or creating data.
AcademicIntent academicIntent(String raw) {
  if (raw.trim().isEmpty || raw.length > 180) return AcademicIntent.unsupported;
  final q = academicNormalize(raw);
  bool has(String word) => _phrase(q, word);
  if (['nguoi khac', 'ban toi', 'sinh vien nao', 'other student', 'password',
       'mat khau', 'sua diem danh', 'xoa diem danh'].any(has)) {
    return AcademicIntent.unsupported;
  }
  final today = has('hom nay') || has('today');
  final week = has('tuan nay') || has('this week');
  final attendance = has('vang') || has('absent') || has('absence') || has('absences') ||
      has('di muon') || has('late') || has('di hoc') || has('present') ||
      has('ty le') || has('ti le') || has('rate') || has('diem danh') || has('attendance');
  // The term report must not silently answer a question about another period.
  final dateSpecific = academicPreviousTermPhrase.hasMatch(raw) || RegExp(r'\b\d{1,2}[/.-]\d{1,2}\b').hasMatch(raw) ||
      RegExp(r'\b(tuan|thang|week|month) \d{1,2}\b').hasMatch(q) ||
      ['hom qua','ngay mai','thang nay','thang truoc','yesterday','tomorrow',
        'last month','this month','tuan truoc','last week','ky truoc','previous term'].any(has);
  if (attendance && (today || week || dateSpecific)) return AcademicIntent.unsupported;
  if (!attendance && (has('lich') || has('schedule') ||
      has('buoi day') || has('buoi hoc') || has('lessons'))) {
    if (dateSpecific) return AcademicIntent.unsupported;
    if (today) return AcademicIntent.today;
    if (week) return AcademicIntent.week;
    return AcademicIntent.unsupported;
  }
  if (has('co phep') || has('excused')) return AcademicIntent.excused;
  if (has('vang') || has('absent') || has('absence') || has('absences')) return AcademicIntent.absent;
  if (has('di muon') || has('late')) return AcademicIntent.late;
  if (has('ty le') || has('ti le') || has('rate')) return AcademicIntent.rate;
  if (has('di hoc') || has('present')) return AcademicIntent.present;
  if (has('diem danh') || has('attendance')) return AcademicIntent.summary;
  return AcademicIntent.unsupported;
}

class AcademicAnswer {
  final String scope, message;
  final bool available;
  const AcademicAnswer(this.scope, this.message, {this.available = true});
}

/// The caller selects the school, role and term from the authenticated
/// workspace. No names, identifiers or arbitrary filters are sent to the API.
AcademicAnswer academicAttendanceAnswer(AnalyticsReport report, {
  required AcademicIntent intent,
  required String role,
  required String question,
  String course = '',
  required bool vi,
}) {
  String tr(String vietnamese, String english) => vi ? vietnamese : english;
  final term = '${report.term.semester} · ${report.term.academicYear.isEmpty ? report.term.legacyYear : report.term.academicYear}';
  final scope = role == 'student' ? tr('Kết quả của bạn','Your records') : tr('Các lớp bạn phụ trách','Your assigned classes');
  var label = '$term · $scope';
  AcademicAnswer unavailable(String text) => AcademicAnswer(label, text, available: false);
  if(report.meta?.source=='unconfigured'){
    return unavailable(tr('Trường chưa kết nối dữ liệu thời khóa biểu và điểm danh.',
      'The school timetable and attendance source is not configured.'));
  }
  if (!report.complete || report.totals.unavailable > 0) {
    return unavailable(tr('Dữ liệu chưa đầy đủ hoặc chưa kết nối. Tôi chưa thể đưa ra số liệu chính xác.',
      'The report is incomplete or unavailable. I cannot provide an exact count.'));
  }
  if (!['student','lecturer'].contains(role)) {
    return unavailable(tr('Vai trò này chưa được hỗ trợ.','This role is not supported.'));
  }
  final q = academicNormalize(question);
  // HK01 and HK1 are equivalent labels for question matching only. The
  // exact server term identity (including year) is always used in requests.
  String normalizeTerm(String value)=>academicNormalize(value).replaceAllMapped(
    RegExp(r'\b(?:hk|hoc ky|semester|term)\s*0?([1-3])\b'),(m)=>'hk${m.group(1)}');
  final requestedTerm = RegExp(r'\bhk[1-3]\b').firstMatch(normalizeTerm(question))?.group(0);
  final selectedTerm = normalizeTerm(report.term.semester).replaceAll(' ','');
  final requestedYear = RegExp(r'\b20\d{2}\s*[-–/]\s*20\d{2}\b').firstMatch(question)?.group(0);
  if ((requestedTerm != null && requestedTerm != selectedTerm) ||
      (requestedYear != null && academicNormalize(requestedYear) != academicNormalize(report.term.academicYear))) {
    return unavailable(tr('Hãy chọn đúng học kỳ và năm học trong danh sách trước khi hỏi.',
      'Select the requested term and academic year before asking.'));
  }
  final c = academicNormalize(course);
  bool matches(AnalyticsGroup group) {
    final keys = [group.title, group.sectionCode, group.courseCode]
        .map(academicNormalize).where((s) => s.isNotEmpty).toSet();
    return c.isNotEmpty ? keys.any((s) => s.contains(c)) :
        keys.any((s) => _phrase(q,s));
  }
  final groups = report.groups.values.where(matches).toList();
  final courseRequested = c.isNotEmpty || groups.isNotEmpty ||
      (_phrase(q,'mon') && !_phrase(q,'tat ca cac mon') && !_phrase(q,'tat ca mon')) ||
      _phrase(q,'subject') || _phrase(q,'course');
  AnalyticsTotals totals = report.totals;
  if (courseRequested) {
    if (groups.length != 1) {
      final names = (groups.isEmpty ? report.groups.values : groups)
          .take(8).map((g) => '${g.title} (${g.sectionCode.isEmpty ? g.courseCode : g.sectionCode})').join('\n');
      return unavailable(tr('Hãy nhập đúng tên hoặc mã lớp học phần. Các lựa chọn:\n$names',
        'Enter the exact course or section code. Choices:\n$names'));
    }
    totals = groups.single.totals;
    label += ' · ${groups.single.title} [${groups.single.sectionCode}]';
  }
  if(totals.lessons==0){
    return unavailable(tr('Không có buổi học phù hợp trong kỳ đã chọn. Chưa có kết quả để thống kê.',
      'There are no matching lessons in this term. No results to summarize.'));
  }
  final counts = totals.counts;
  final unit = role == 'student' ? tr('buổi','lesson(s)') : tr('lượt sinh viên','student occurrences');
  final unknown = tr('Chờ kết quả: ${counts['pending']}. Chưa ghi nhận: ${counts['unrecorded']}. Nghỉ có phép: ${counts['excused']}. Không tính các mục này là vắng không phép.',
    'Pending: ${counts['pending']}. Unrecorded: ${counts['unrecorded']}. Excused: ${counts['excused']}. These do not count as unexcused absences.');
  if(totals.counted==0&&(intent!=AcademicIntent.excused||counts['excused']==0)){
    return unavailable(tr('Chưa có kết quả điểm danh đã chốt để trả lời chính xác.\n\n$unknown',
      'No finalized attendance results are available for an exact answer.\n\n$unknown'));
  }
  String main;
  switch (intent) {
    case AcademicIntent.absent:
      main = tr('Vắng không phép: ${counts['absent']} $unit.','Unexcused absence: ${counts['absent']} $unit.');
      break;
    case AcademicIntent.excused:
      main = tr('Nghỉ có phép: ${counts['excused']} $unit.','Excused absence: ${counts['excused']} $unit.');
      break;
    case AcademicIntent.late:
      main = tr('Đi muộn: ${counts['late']} $unit.','Late: ${counts['late']} $unit.');
      break;
    case AcademicIntent.present:
      final count = counts['present']! + counts['late']!;
      main = tr('Có mặt (gồm đi muộn): $count $unit.','Attended (including late): $count $unit.');
      break;
    case AcademicIntent.rate:
      final rate = totals.rate;
      main = rate == null ? tr('Chưa có kết quả đủ điều kiện để tính tỷ lệ.','No eligible result for an attendance rate.') :
        tr('Tỷ lệ có mặt: $rate% trên ${totals.counted} $unit đã chốt.','Attendance rate: $rate% across ${totals.counted} finalized $unit.');
      break;
    case AcademicIntent.summary:
      main = tr('Có mặt đúng giờ: ${counts['present']}; đi muộn: ${counts['late']}; vắng không phép: ${counts['absent']}.',
        'Present: ${counts['present']}; late: ${counts['late']}; unexcused absence: ${counts['absent']}.');
      break;
    default:
      return unavailable(tr('Hãy chọn câu hỏi về điểm danh của học kỳ này.','Choose a question about attendance in this term.'));
  }
  return AcademicAnswer(label,'$main\n\n$unknown');
}

bool _zonesInitialized = false;
AcademicAnswer academicScheduleAnswer(ApiSchedule schedule,{
  required AcademicIntent intent, required bool vi, required DateTime now,
}) {
  String tr(String vietnamese,String english) => vi ? vietnamese : english;
  final scope = '${schedule.weekStart ?? '—'} – ${schedule.weekEnd ?? '—'}';
  if (!schedule.connected || schedule.truncated || schedule.reviewTruncated || schedule.reviewUnavailable ||
      schedule.timeZone == null || schedule.weekStart == null || schedule.weekEnd == null) {
    return AcademicAnswer(scope,tr('Lịch chưa đầy đủ; không thể đếm chính xác.','The timetable is incomplete; an exact count is unavailable.'),available:false);
  }
  if (!_zonesInitialized) { tzdata.initializeTimeZones(); _zonesInitialized = true; }
  final zone = tz.getLocation(schedule.timeZone!);
  final localNow = tz.TZDateTime.from(schedule.serverNow ?? now,zone);
  final localDay = DateTime(localNow.year,localNow.month,localNow.day);
  final from = DateTime.parse(schedule.weekStart!);
  final to = DateTime.parse(schedule.weekEnd!);
  // A fixed academic term may be outside today's calendar week. Do not
  // report that archived or future term's clamped week as "this week".
  if (localDay.isBefore(from) || !localDay.isBefore(to)) {
    return AcademicAnswer(scope,tr('Thời gian hiện tại ngoài tuần lịch của học kỳ này.','The current date is outside this term’s timetable week.'),available:false);
  }
  bool inPeriod(ApiScheduleSession s) {
    if(intent == AcademicIntent.week) return true;
    final day = tz.TZDateTime.from(s.startAt,zone);
    return day.year==localNow.year && day.month==localNow.month && day.day==localNow.day;
  }
  final confirmed = schedule.sessions.where((s) => !s.cancelled && inPeriod(s)).toList();
  final cancelled = schedule.sessions.where((s) => s.cancelled && inPeriod(s)).length;
  final review = schedule.reviewSessions.where(inPeriod).length;
  final title = intent==AcademicIntent.today ? tr('Hôm nay','Today') : tr('Tuần này','This week');
  return AcademicAnswer('$title · $scope · ${tr('Tất cả môn','All courses')}',tr(
    'Có ${confirmed.length} buổi đã xác nhận. Buổi đã hủy: $cancelled; buổi trùng đang chờ kiểm tra: $review (không tính vào lịch đã xác nhận).',
    '${confirmed.length} confirmed lesson(s). Cancelled: $cancelled; conflicting lessons pending review: $review (excluded from confirmed lessons).'));
}

/// Own service, with explicit read-only operations only. No writes, background
/// tasks, model providers or persistence of questions/answers.
class AcademicAssistantService {
  final String uid, schoolId, role;
  final QrApiClient Function(String) _clientFor;
  final void Function(String) _checkAccount;
  AcademicAssistantService({
    required this.uid, required this.schoolId, required this.role,
    QrApiClient Function(String)? clientFor,
    void Function(String)? checkAccount,
  }) : _clientFor = clientFor ?? attendanceClient,
       _checkAccount = checkAccount ?? requireAttendanceAccount {
    if (!['student','lecturer'].contains(role)) throw ArgumentError('Unsupported assistant role');
  }

  /// A batch of bounded, authorized catalog pages. Preserve the cursor when
  /// the history is very large; the UI can explicitly load older pages.
  Future<AnalyticsTermCatalog> catalog({
    AnalyticsTermCatalog? previous, required bool Function() active,
  }) async {
    final result=previous??AnalyticsTermCatalog();
    if(result.complete)return result;
    void authorize(){
      if(!active())throw StateError('Assistant closed');
      _checkAccount(uid);
    }
    authorize();
    final client=_clientFor(uid);
    try{
      // 12 x 150 sessions per interaction; no unbounded scans or parallel fanout.
      for(var i=0;i<12&&!result.complete;i++){
        authorize();
        final cursor=result.nextCursor;
        final raw=await client.attendanceAnalytics(schoolId:schoolId,role:role,action:'terms',
          data:{if(cursor!=null)'cursor':cursor,if(result.meta!=null)'version':result.meta!.version});
        authorize();
        result.append(AnalyticsCatalog.fromJson(raw,schoolId,role),requestedCursor:cursor);
      }
      return result;
    }finally{client.close();}
  }

  Future<AcademicAnswer> answer({
    required String question,
    required bool vi,
    AnalyticsTerm? term,
    String course = '',
    required bool Function() active,
    String? catalogVersion,
    void Function(int)? reportProgress,
  }) async {
    String tr(String vietnamese,String english) => vi ? vietnamese : english;
    final intent = academicIntent(question);
    if (intent == AcademicIntent.unsupported) {
      return AcademicAnswer('',tr('Tôi hỗ trợ số buổi vắng, có phép, đi muộn, tỷ lệ điểm danh của học kỳ đang chọn và lịch hôm nay/tuần này. Hãy chọn một câu hỏi hoặc nhập tên môn.',
        'I support absences, excused absences, lateness, attendance rate in the selected term and today/this week’s schedule. Choose a question or enter a course.'),available:false);
    }
    if (intent != AcademicIntent.today && intent != AcademicIntent.week && term == null) {
      return AcademicAnswer('',tr('Hãy chọn học kỳ trước.','Select a term first.'),available:false);
    }
    void authorize() {
      if (!active()) throw StateError('Assistant closed');
      _checkAccount(uid);
    }
    authorize();
    final client = _clientFor(uid);
    try {
      if (intent == AcademicIntent.today || intent == AcademicIntent.week) {
        // Fixed-term scopes ask the server for its current academic week;
        // ordinary schools use the relative calendar week zero.
        final fixed=RegExp(r'^self-[a-f0-9]{32}$').hasMatch(schoolId)||['demo-personal-school','demo-k46-school'].contains(schoolId);
        final result = await client.schedule(schoolId:schoolId,role:role,weekOffset:fixed?null:0);
        authorize();
        return academicScheduleAnswer(result,intent:intent,vi:vi,now:DateTime.now());
      }
      final selectedTerm = term!;
      final report = AnalyticsReport(selectedTerm);
      // One request at a time; never show the partially accumulated result.
      // The existing analytics version/cursor validation detects changed data.
      // Sequential requests retain the server's bounded page sizes. Allow
      // 800 lecturer or 3200 student occurrences, with visible progress and
      // cancellation. Never interpret a partial report as a final count.
      for (var i=0; i<200 && !report.complete; i++) {
        authorize();
        final cursor=report.nextCursor;
        final raw=await client.attendanceAnalytics(schoolId:schoolId,role:role,action:'report',data:{
          'term':selectedTerm.toJson(),
          if(cursor!=null)'cursor':cursor,
          if(report.meta!=null||catalogVersion!=null)'version':report.meta?.version??catalogVersion!,
        });
        authorize();
        report.append(AnalyticsPage.fromJson(raw,schoolId,role,selectedTerm),requestedCursor:cursor);
        reportProgress?.call(report.scanned);
      }
      authorize();
      if(!report.complete)return AcademicAnswer('',tr(
        'Báo cáo rất dài, đã đọc ${report.scanned} buổi nhưng chưa đầy đủ. Hãy mở mục Thống kê điểm danh để tiếp tục tải và xem kết quả.',
        'The report is very large. ${report.scanned} occurrences were scanned but the report is incomplete. Open attendance statistics to continue loading.'),available:false);
      return academicAttendanceAnswer(report,intent:intent,role:role,question:question,course:course,vi:vi);
    } finally { client.close(); }
  }
}
