import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:qr_attendly/models/ApiSchedule.dart';

class QrApiException implements Exception {
  final String code;
  final int? status;
  final String? message;
  const QrApiException(this.code, {this.status, this.message});
  @override
  String toString() => 'QR API: $code';
}

/// Bearer token is injected per request, never saved in preferences or URLs.
/// Supports Flutter web and mobile using the already-resolved http package.
class QrApiClient {
  final Uri _base;
  final http.Client _client;
  final Future<String?> Function(bool forceRefresh) tokenProvider;
  QrApiClient({
    required String baseUrl, required this.tokenProvider, http.Client? client,
  }) : _base = _validateBase(baseUrl), _client = client ?? http.Client();

  static Uri _validateBase(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' &&
          !(uri.scheme == 'http' && ['localhost','127.0.0.1','10.0.2.2'].contains(uri.host)))) {
      throw const QrApiException('INVALID_BASE_URL');
    }
    return uri;
  }

  Uri _uri(String path, Map<String, String> query) {
    final prefix = _base.path.replaceFirst(RegExp(r'/+$'), '');
    return _base.replace(path: '$prefix$path', queryParameters: query);
  }

  Future<http.Response> _send(Uri uri, bool forceRefresh, {String method = 'GET', Map<String, dynamic>? data}) async {
    final token = await tokenProvider(forceRefresh);
    if (token == null || token.isEmpty) throw const QrApiException('UNAUTHENTICATED', status: 401);
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    return (() async {
      final streamed = await _client.send(request);
      return http.Response.fromStream(streamed);
    })().timeout(const Duration(seconds: 15));
  }

  Future<ApiSchedule> schedule({required String schoolId, required String role, int? weekOffset}) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['student','lecturer'].contains(role)) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final uri = _uri('/v1/schools/$schoolId/schedule', {'role': role, if (weekOffset != null) 'weekOffset': '$weekOffset'});
    var response = await _send(uri, false);
    if (response.statusCode == 401) response = await _send(uri, true);
    if (response.statusCode != 200) {
      throw QrApiException('REQUEST_FAILED', status: response.statusCode);
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid API response.');
    return ApiSchedule.fromJson(decoded, expectedSchool: schoolId, expectedRole: role);
  }

  Future<void> verifyWorkspace({required String schoolId,required String role})async{
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||!['student','lecturer'].contains(role))
      throw const QrApiException('INVALID_SCOPE');
    final uri=_uri('/v1/schools/$schoolId/workspace',{'role':role});
    var response=await _send(uri,false);
    if(response.statusCode==401)response=await _send(uri,true);
    if(response.statusCode!=200)throw QrApiException('REQUEST_FAILED',status:response.statusCode);
    final result=jsonDecode(utf8.decode(response.bodyBytes));
    final grant=result is Map?result['membership']:null;
    if(grant is! Map||grant['schoolId']!=schoolId||grant['role']!=role||grant['status']!='active')
      throw const FormatException('Invalid workspace.');
  }

  Future<Map<String,dynamic>> independentClass(String action,Map<String,dynamic> data)async{
    if(!['create','join','join-preview','invite','rotate'].contains(action))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/independent-classes/$action',data);
    final id=result['classId'];
    if(id is! String||!RegExp(r'^self-[a-f0-9]{32}$').hasMatch(id)||
      (data.containsKey('classId')&&id!=data['classId']))throw const FormatException('Invalid independent class scope.');
    return result;
  }

  Future<Map<String,dynamic>> _lifecycleRequest(String path,{Map<String,String> query=const {},Map<String,dynamic>? body})async{
    // Paths are constructed only by the scoped lifecycle methods below.
    final uri=_uri(path,query);
    var response=await _send(uri,false,method:body==null?'GET':'POST',data:body);
    if(body==null&&response.statusCode==401)response=await _send(uri,true);
    final data=jsonDecode(utf8.decode(response.bodyBytes));
    if(data is! Map<String,dynamic>)throw const FormatException('Invalid lifecycle response.');
    if(response.statusCode!=200){
      final error=data['error'];
      throw QrApiException(error is Map&&error['code'] is String?error['code'] as String:'REQUEST_FAILED',status:response.statusCode);
    }
    return data;
  }

  Future<Map<String,dynamic>> profile({Map<String,dynamic>? changes}) =>
    _lifecycleRequest('/v1/me/profile',body:changes);

  Future<Map<String,dynamic>> changeInitialDemoPassword(String password) =>
    _lifecycleRequest('/v1/me/demo-password/change',body:{'password':password});

  Future<Map<String,dynamic>> deferInitialDemoPassword() =>
    _lifecycleRequest('/v1/me/demo-password/defer',body:{});

  Future<Map<String,dynamic>> linkSchoolIdentity(String schoolId) async {
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId))throw const QrApiException('INVALID_SCOPE');
    final response=await _send(_uri('/v1/me/school-link/$schoolId',{}),true,method:'POST',data:{});
    final result=jsonDecode(utf8.decode(response.bodyBytes));
    if(response.statusCode!=200||result is! Map<String,dynamic>)throw QrApiException(
      result is Map&&result['error'] is Map?result['error']['code'].toString():'REQUEST_FAILED',status:response.statusCode);
    return result;
  }

  Future<String> resolveDemoIdentifier(String schoolId,String identifier)async{
    if(_base.scheme!='http'||!['localhost','127.0.0.1'].contains(_base.host)||schoolId!='demo-k46-school'||
      !RegExp(r'^\d{10}$').hasMatch(identifier))throw const QrApiException('INVALID_SCOPE');
    final request=http.Request('POST',_uri('/v1/demo-school/resolve-id',{}))
      ..followRedirects=false..headers['Content-Type']='application/json'
      ..body=jsonEncode({'schoolId':schoolId,'identifier':identifier});
    final response=await (()async=>http.Response.fromStream(await _client.send(request)))().timeout(const Duration(seconds:15));
    final value=jsonDecode(utf8.decode(response.bodyBytes));
    final email=value is Map?value['email']:null;
    if(response.statusCode!=200||email is! String||!RegExp(r'^[a-z0-9-]+@example\.test$').hasMatch(email))
      throw const QrApiException('INVALID_LOGIN');
    return email;
  }

  Future<Map<String,dynamic>> timetableReview(String schoolId,String role){
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||!['student','lecturer','school_admin'].contains(role))
      throw const QrApiException('INVALID_SCOPE');
    return _lifecycleRequest('/v1/schools/$schoolId/timetable/review',query:{'role':role});
  }

  Future<Map<String,dynamic>> operationsStatus()=>_lifecycleRequest('/v1/admin/operations/status');

  Future<Map<String,dynamic>> platformDirectory({required String kind,String? cursor})async{
    if(!['schools','account-audit','school-audit'].contains(kind))throw const QrApiException('INVALID_SCOPE');
    final value=await _lifecycleRequest('/v1/admin/directory/$kind',query:{if(cursor!=null)'cursor':cursor});
    if(value['scope']!='platform'||value['kind']!=kind)throw const FormatException('Invalid platform scope.');
    return value;
  }

  Future<Map<String,dynamic>> accountLifecycle(String action){
    if(!['status','request-deletion','cancel-deletion'].contains(action))throw const QrApiException('INVALID_SCOPE');
    return _lifecycleRequest('/v1/me/account/$action',body:action=='status'?null:{});
  }

  Future<Map<String,dynamic>> schoolMembers({required String schoolId,required String action,String? cursor,String? uid,String? role,String? reason}){
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||!['list','audit','suspend','revoke','restore'].contains(action))
      throw const QrApiException('INVALID_SCOPE');
    final read=['list','audit'].contains(action);
    return _lifecycleRequest('/v1/schools/$schoolId/members/$action',query:{if(read&&cursor!=null)'cursor':cursor},
      body:read?null:{'uid':uid,'role':role,'reason':reason});
  }

  Future<Map<String,dynamic>> platformAccounts({required String action,String? cursor,String? uid,String? reason,bool roleDetails=false}){
    if(!['list','deletion-list','suspend','restore','approve-deletion','reject-deletion'].contains(action))
      throw const QrApiException('INVALID_SCOPE');
    final read=['list','deletion-list'].contains(action);
    return _lifecycleRequest('/v1/admin/accounts/$action',query:{if(read&&cursor!=null)'cursor':cursor,if(action=='list'&&uid!=null)'uid':uid,if(action=='list'&&roleDetails)'roleDetails':'1'},
      body:read?null:{'uid':uid,'reason':reason});
  }

  Future<Map<String,dynamic>> claimSchoolApi() async {
    // Refresh the verified identity claim after Firebase email verification.
    final response=await _send(_uri('/v1/me/school-api/claim',{}),true,method:'POST',data:{});
    if(response.statusCode!=200)throw QrApiException('REQUEST_FAILED',status:response.statusCode);
    final data=jsonDecode(utf8.decode(response.bodyBytes));
    if(data is! Map<String,dynamic>||data['linked'] is! List||data['partial'] is! bool)
      throw const FormatException('Invalid school API claim response.');
    return data;
  }

  Future<Map<String,dynamic>> schoolApiSync({required String schoolId,required bool request}) async {
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId))
      throw const QrApiException('INVALID_SCOPE');
    final path='/v1/schools/$schoolId/school-api/${request?'request':'status'}';
    final uri=_uri(path,{});
    var response=await _send(uri,false,method:request?'POST':'GET',data:request?{}:null);
    if(!request&&response.statusCode==401)response=await _send(uri,true);
    final data=jsonDecode(utf8.decode(response.bodyBytes));
    if(data is! Map<String,dynamic>)throw const FormatException('Invalid sync response.');
    if(response.statusCode!=200){
      final error=data['error'];
      throw QrApiException(error is Map&&error['code'] is String?error['code'] as String:'REQUEST_FAILED',status:response.statusCode);
    }
    if(data['schoolId']!=schoolId||data['configured'] is! bool||data['status'] is! String)
      throw const FormatException('Invalid sync scope.');
    return data;
  }

  Future<Map<String,dynamic>> teachingSchedule({required String weekStart})async{
    final uri=_uri('/v1/me/teaching-schedule',{'weekStart':weekStart});
    var response=await _send(uri,false);
    if(response.statusCode==401)response=await _send(uri,true);
    if(response.statusCode!=200)throw QrApiException('REQUEST_FAILED',status:response.statusCode);
    final data=jsonDecode(utf8.decode(response.bodyBytes));
    if(data is! Map<String,dynamic>||data['items'] is! List||data['schools'] is! List||
      data['weekStart'] is! String||data['timeZone']!='Asia/Ho_Chi_Minh')throw const FormatException('Invalid teaching schedule.');
    return data;
  }

  Future<Map<String,dynamic>> smartTimetable({required String action,required String csv,String? previewHash})async{
    if(!['preview','publish'].contains(action)||(action=='publish'&&previewHash==null))
      throw const QrApiException('INVALID_SCOPE');
    final data=await _notificationPost('/v1/independent-timetable/$action',{'csv':csv,if(previewHash!=null)'previewHash':previewHash},
      exposeValidationMessage:true);
    if(data['published']!=(action=='publish')||data['previewHash'] is! String||data['classes'] is! List)
      throw const FormatException('Invalid timetable response.');
    return data;
  }

  Future<Map<String, dynamic>> timetable({
    required String schoolId, required String action,
    String? csv, String? timeZone,
  }) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['roster', 'preview', 'import'].contains(action)) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final method = action == 'roster' ? 'GET' : 'POST';
    final uri = _uri('/v1/schools/$schoolId/timetable/$action', {});
    final data = method == 'POST' ? <String, dynamic>{'csv': csv, 'timeZone': timeZone} : null;
    var response = await _send(uri, false, method: method, data: data);
    if (response.statusCode == 401 && method == 'GET') response = await _send(uri, true);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid response.');
    if (response.statusCode != 200) {
      final error = decoded['error'];
      throw QrApiException('REQUEST_FAILED', status: response.statusCode,
        message: [400, 409].contains(response.statusCode) && error is Map
          ? error['message'] as String? : null);
    }
    if (decoded['schoolId'] != schoolId) throw const FormatException('Invalid school scope.');
    return decoded;
  }

  Future<Map<String, dynamic>> attendance({
    required String schoolId, required String action, required Map<String, dynamic> data,
  }) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['open','status','close','check-in','records-week','records-lesson','records-correct','records-history'].contains(action)) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final uri = _uri('/v1/schools/$schoolId/attendance/$action', {});
    // No automatic write retry: an ambiguous response is handled by a fresh status read.
    final response = await _send(uri, false, method: 'POST', data: data);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid attendance response.');
    if (response.statusCode != 200) {
      final error = decoded['error'];
      final code = error is Map ? error['code'] : null;
      throw QrApiException(code is String ? code : 'REQUEST_FAILED', status: response.statusCode);
    }
    if (decoded['schoolId'] != schoolId) throw const FormatException('Invalid school scope.');
    return decoded;
  }

  Future<Map<String, dynamic>> leave({
    required String schoolId, required String action, required Map<String,dynamic> data,
  }) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['week','lesson','submit','withdraw','review'].contains(action)) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final response=await _send(_uri('/v1/schools/$schoolId/leave/$action', {}), false, method:'POST',data:data);
    final decoded=jsonDecode(utf8.decode(response.bodyBytes));
    if(decoded is! Map<String,dynamic>)throw const FormatException('Invalid leave response.');
    if(response.statusCode!=200){
      final error=decoded['error'];
      final code=error is Map?error['code']:null;
      throw QrApiException(code is String?code:'REQUEST_FAILED',status:response.statusCode);
    }
    if(decoded['schoolId']!=schoolId)throw const FormatException('Invalid school scope.');
    return decoded;
  }

  Future<Map<String, dynamic>> notifications({
    required String schoolId, required String role, required String action,
    Map<String,dynamic> data = const {},
  }) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['student','lecturer'].contains(role) ||
        !['list','read','preferences','enable-defaults','lesson-settings','hide','restore','read-all','hide-read'].contains(action) || data.containsKey('role')) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final result=await _notificationPost('/v1/schools/$schoolId/notifications/$action',{'role':role,...data});
    if(result['schoolId']!=schoolId||result['role']!=role)throw const FormatException('Invalid notification scope.');
    return result;
  }

  Future<Map<String,dynamic>> announcements({required String schoolId,required String role,
    required String action,Map<String,dynamic> data=const {}})async{
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||
      !['student','lecturer','school_admin'].contains(role)||!['list','targets','publish','retract'].contains(action)||
      data.containsKey('role'))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/schools/$schoolId/announcements/$action',{'role':role,...data});
    if(result['schoolId']!=schoolId||result['role']!=role)throw const FormatException('Invalid announcement scope.');
    return result;
  }

  Future<Map<String,dynamic>> personalExams({required String uid,required String action,
    required Map<String,dynamic> data})async{
    if(!['list','save','delete'].contains(action)||data.containsKey('uid'))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/me/personal-exams/$action',data);
    if(result['uid']!=uid||result['source']!='personal')throw const FormatException('Invalid personal exam scope.');
    return result;
  }

  Future<Map<String,dynamic>> exams({required String schoolId,required String role,
    required String action,Map<String,dynamic> data=const {}})async{
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||
      !['student','lecturer','school_admin'].contains(role)||!['list','targets','preview','publish','cancel','import-preview','import-publish'].contains(action)||
      data.containsKey('role'))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/schools/$schoolId/exams/$action',{'role':role,...data});
    if(result['schoolId']!=schoolId||result['role']!=role)throw const FormatException('Invalid exam scope.');
    return result;
  }

  Future<Map<String,dynamic>> attendanceAnalytics({required String schoolId,required String role,
    required String action,Map<String,dynamic> data=const {}})async{
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||
      !['student','lecturer','school_admin'].contains(role)||!['meta','terms','report','policy','school-day','school-day-detail','school-classes'].contains(action)||
      data.containsKey('role'))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/schools/$schoolId/analytics/$action',{'role':role,...data});
    if(result['schoolId']!=schoolId||result['role']!=role)throw const FormatException('Invalid analytics scope.');
    return result;
  }

  Future<Map<String,dynamic>> platformAnalytics()async{
    final result=await _notificationPost('/v1/admin/analytics',{});
    if(result['scope']!='platform')throw const FormatException('Invalid platform analytics.');
    return result;
  }

  Future<Map<String,dynamic>> lessonChange({required String schoolId,required String action,
    required Map<String,dynamic> data})async{
    if(!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId)||
      !['cancel','makeup','audit'].contains(action))throw const QrApiException('INVALID_SCOPE');
    final result=await _notificationPost('/v1/schools/$schoolId/lesson-changes/$action',data);
    if(result['schoolId']!=schoolId)throw const FormatException('Invalid lesson change scope.');
    return result;
  }

  Future<void> pushDevice({required String token, required bool register, String language='en', String? sound}) async {
    final result=await _notificationPost('/v1/me/push-device',{
      'action':register?'register':'remove','token':token,if(register)'language':language,if(register&&sound!=null)'sound':sound,
    });
    if(result['registered']!=register)throw const FormatException('Invalid push registration result.');
  }

  Future<Map<String,dynamic>> _notificationPost(String path,Map<String,dynamic> data,{bool exposeValidationMessage=false}) async {
    final response=await _send(_uri(path,{}),false,method:'POST',data:data);
    final decoded=jsonDecode(utf8.decode(response.bodyBytes));
    if(decoded is! Map<String,dynamic>)throw const FormatException('Invalid notification response.');
    if(response.statusCode!=200){
      final err=decoded['error'];
      final code=err is Map?err['code']:null;
      throw QrApiException(code is String?code:'REQUEST_FAILED',status:response.statusCode,
        message:exposeValidationMessage&&[400,409,429].contains(response.statusCode)&&err is Map&&err['message'] is String?err['message'] as String:null);
    }
    return decoded;
  }

  void close() => _client.close();
}
