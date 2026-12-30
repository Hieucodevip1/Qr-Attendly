/// Sanitized platform telemetry. Unknown/failed reads are distinct from zeros.
class PlatformBoundedCount {
  final int count;
  final bool truncated;
  const PlatformBoundedCount(this.count,this.truncated);
  static PlatformBoundedCount? fromJson(Object? raw){
    if(raw==null)return null;
    if(raw is! Map||raw['count'] is! int||raw['count']<0||raw['count']>50||raw['truncated'] is! bool)
      throw const FormatException('Invalid operation count.');
    return PlatformBoundedCount(raw['count'] as int,raw['truncated'] as bool);
  }
  String get label=>'$count${truncated?'+':''}';
}
class PlatformWorker {
  static const ids=['lesson-reminders','school-api-sync','school-attendance-sync','account-deletion','notification-push','independent-push'];
  static const statuses=['healthy','degraded','error','stale','running','unknown'];
  final String id,status;
  final DateTime? lastAttempt,lastFinished,lastSuccess;
  final int failed;
  final int? configured;
  final bool truncated,scheduled;
  const PlatformWorker({required this.id,required this.status,required this.scheduled,required this.failed,
    required this.truncated,this.lastAttempt,this.lastFinished,this.lastSuccess,this.configured});
  static DateTime? _date(Object? raw){
    if(raw==null)return null;
    if(raw is! String||DateTime.tryParse(raw)==null)throw const FormatException('Invalid operations time.');
    return DateTime.parse(raw);
  }
  factory PlatformWorker.fromJson(Map<String,dynamic> raw){
    final id=raw['id'],status=raw['status'],failed=raw['failed'],configured=raw['configured'];
    if(!ids.contains(id)||!statuses.contains(status)||failed is! int||failed<0||failed>1000000||
      raw['truncated'] is! bool||raw['scheduled'] is! bool||
      (configured!=null&&(configured is! int||configured<0||configured>1000000)))
      throw const FormatException('Invalid worker state.');
    return PlatformWorker(id:id as String,status:status as String,scheduled:raw['scheduled'] as bool,
      failed:failed,truncated:raw['truncated'] as bool,configured:configured as int?,
      lastAttempt:_date(raw['lastAttemptAt']),lastFinished:_date(raw['lastFinishedAt']),lastSuccess:_date(raw['lastSuccessAt']));
  }
}
class PlatformOperations {
  final DateTime checkedAt;
  final List<PlatformWorker> workers;
  final PlatformBoundedCount? deletionQueue,connectorErrors;
  final int? responseMs;
  const PlatformOperations({required this.checkedAt,required this.workers,this.deletionQueue,this.connectorErrors,this.responseMs});
  factory PlatformOperations.fromJson(Map<String,dynamic> raw,{int? responseMs}){
    final date=PlatformWorker._date(raw['checkedAt']),items=raw['items'];
    if(date==null||raw['requestPath']!='reachable'||items is! List||items.length>PlatformWorker.ids.length)
      throw const FormatException('Invalid operations snapshot.');
    final workers=items.map((v)=>PlatformWorker.fromJson(Map<String,dynamic>.from(v as Map))).toList();
    if(workers.map((w)=>w.id).toSet().length!=workers.length)throw const FormatException('Duplicate operations worker.');
    return PlatformOperations(checkedAt:date,workers:workers,responseMs:responseMs,
      deletionQueue:PlatformBoundedCount.fromJson(raw['deletionQueue']),
      connectorErrors:PlatformBoundedCount.fromJson(raw['connectorErrors']));
  }
  int get healthy=>workers.where((w)=>w.status=='healthy').length;
  int get attention=>workers.where((w)=>['degraded','error','stale'].contains(w.status)).length;
  int get unknown=>PlatformWorker.ids.length-workers.where((w)=>w.status!='unknown').length;
}
