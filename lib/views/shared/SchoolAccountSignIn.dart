import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/controllers/Shared/UserSessionController.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/GoogleAccountService.dart';
import 'package:qr_attendly/services/NotificationServices.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/utils/auth_feedback.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

String profileText(String vi, String en) =>
    Get.locale?.languageCode == 'vi' ? vi : en;
bool schoolSsoSupported(SchoolInfo s) =>
    RegExp(r'^oidc\.[A-Za-z0-9_-]{1,80}$').hasMatch(s.authProviderId);
bool demoSchoolSupported(SchoolInfo s) =>
    RestApiConfig.localDemo && s.id == 'demo-k46-school' && s.authMode == 'demo_school';

class _SchoolAccountMatch {
  final String collection, docId, email;
  final bool lecturer;
  const _SchoolAccountMatch(this.collection, this.docId, this.email, this.lecturer);
}

/// Design Studio V2 "Đăng nhập trường": school picker + school-issued code +
/// password. One form signs in both students and lecturers; the role is
/// resolved from the bound Firestore profile instead of a separate role step.
class SchoolAccountSignIn extends StatefulWidget {
  final Future<List<SchoolInfo>> Function()? loadSchools;
  const SchoolAccountSignIn({super.key, this.loadSchools});
  @override
  State<SchoolAccountSignIn> createState() => _SchoolAccountSignInState();
}

class _SchoolAccountSignInState extends State<SchoolAccountSignIn> {
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController(), _password = TextEditingController();
  List<SchoolInfo> _schools = const [];
  bool _schoolsLoading = true;
  String? _schoolsErrorKey;
  Future<SchoolCatalogueResult>? _schoolsPending;
  String _school = '';
  String? _messageKey;
  bool _busy = false, _success = false;

  @override
  void initState() {
    super.initState();
    _loadCatalogue();
  }

  /// Loads or reloads the school catalogue. Concurrent callers share the
  /// in-flight request so opening the picker while loading does not duplicate it.
  Future<SchoolCatalogueResult> _loadCatalogue() {
    final pending = _schoolsPending;
    if (pending != null) return pending;
    late final Future<SchoolCatalogueResult> future;
    future = _fetchCatalogue().whenComplete(() {
      if (identical(_schoolsPending, future)) _schoolsPending = null;
    });
    _schoolsPending = future;
    return future;
  }

  Future<SchoolCatalogueResult> _fetchCatalogue() async {
    if (mounted) setState(() => _schoolsLoading = true);
    try {
      final list = await (widget.loadSchools != null
          ? widget.loadSchools!() : OrgService.fetchSchools());
      final result = SchoolCatalogueResult(list,
          list.isEmpty ? 'authSchoolCatalogueEmpty' : null);
      if (mounted) {
        setState(() {
          _schools = list;
          _schoolsLoading = false;
          _schoolsErrorKey = result.errorKey;
          if (!list.any((s) => s.id == _school)) {
            _school = '';
            _identifier.clear();
            _password.clear();
          }
        });
      }
      return result;
    } catch (_) {
      if (mounted) {
        setState(() {
          _schoolsLoading = false;
          _schoolsErrorKey = 'authSchoolCatalogueUnavailable';
        });
      }
      return SchoolCatalogueResult(_schools, 'authSchoolCatalogueUnavailable');
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  void _clearFeedback() {
    if (mounted && _messageKey != null) setState(() => _messageKey = null);
  }

  void _feedback(String key, {bool success = false}) {
    if (mounted) setState(() { _messageKey = key; _success = success; });
  }

  Future<void> _clearStoredScope() async {
    final box = GetStorage();
    await box.remove('role');
    await box.remove('schoolId');
    if (Get.isRegistered<UserSessionController>()) {
      Get.find<UserSessionController>().clearSession();
    }
  }

  /// Finds the single school profile (student or lecturer) bound to the code.
  Future<_SchoolAccountMatch?> _findSchoolAccount(
      SchoolInfo school, String identifier) async {
    final db = FirebaseFirestore.instance;
    final results = await Future.wait([
      db.collection('students').where('registrationNumber', isEqualTo: identifier).get(),
      db.collection('lectures').where('lectureId', isEqualTo: identifier).get(),
    ]);
    final students = results[0].docs
        .where((d) => OrgService.schoolIdOf(d.data()) == school.id).toList();
    final lectures = results[1].docs
        .where((d) => OrgService.schoolIdOf(d.data()) == school.id).toList();
    if (students.length + lectures.length != 1) return null;
    if (students.length == 1) {
      final email = (students.single.data()['email'] ?? '').toString().trim();
      if (email.isEmpty) return null;
      return _SchoolAccountMatch('students', students.single.id, email, false);
    }
    final email = (lectures.single.data()['email'] ?? '').toString().trim();
    if (email.isEmpty) return null;
    return _SchoolAccountMatch('lectures', lectures.single.id, email, true);
  }

  Future<void> _signIn(SchoolInfo school) async {
    if (_busy) return;
    _clearFeedback();
    final demo = demoSchoolSupported(school);
    final sso = !demo && !RestApiConfig.localDemo && schoolSsoSupported(school);
    if (!sso && _form.currentState?.validate() != true) return;
    setState(() { _busy = true; _messageKey = null; });
    final identifier = _identifier.text.trim(), password = _password.text;
    var completed = false;
    String? authenticatedUid;
    final auth = FirebaseAuth.instance;
    try {
      if (demo) {
        final client = QrApiClient(baseUrl: RestApiConfig.baseUrl, tokenProvider: (_) async => null);
        String alias;
        try { alias = await client.resolveDemoIdentifier(school.id, identifier); } finally { client.close(); }
        final result = await auth.signInWithEmailAndPassword(email: alias, password: password);
        authenticatedUid = result.user?.uid;
        if (authenticatedUid == null || auth.currentUser?.uid != authenticatedUid) {
          throw StateError('No account');
        }
        await _clearStoredScope();
        if (!mounted || auth.currentUser?.uid != authenticatedUid) return;
        completed = true;
        Get.offAllNamed('/AccountWorkspace', arguments: WorkspaceEntryIntent.school(school.id));
      } else if (sso) {
        final provider = OAuthProvider(school.authProviderId);
        final result = kIsWeb
            ? await auth.signInWithPopup(provider)
            : await auth.signInWithProvider(provider);
        authenticatedUid = result.user?.uid;
        if (authenticatedUid == null || auth.currentUser?.uid != authenticatedUid) {
          throw StateError('No account');
        }
        await _clearStoredScope();
        if (result.user?.emailVerified == true) {
          final client = attendanceClient(authenticatedUid);
          try { await client.linkSchoolIdentity(school.id); } catch (_) {
            // No automatic merging of separate accounts; workspace still
            // verifies grants and explains an unavailable selected school.
          } finally { client.close(); }
        }
        if (!mounted || auth.currentUser?.uid != authenticatedUid) return;
        completed = true;
        Get.offAllNamed('/AccountWorkspace', arguments: WorkspaceEntryIntent.school(school.id));
      } else {
        // School-issued code: resolve the bound profile, then authenticate.
        final match = await _findSchoolAccount(school, identifier);
        if (match == null) { _feedback('authSchoolLoginFailed'); return; }
        final result = await auth.signInWithEmailAndPassword(email: match.email, password: password);
        authenticatedUid = result.user?.uid;
        if (authenticatedUid == null || auth.currentUser?.uid != authenticatedUid) {
          throw StateError('No account');
        }
        final profile = await FirebaseFirestore.instance
            .collection(match.collection).doc(authenticatedUid)
            .get(const GetOptions(source: Source.server));
        final data = profile.data();
        if (data == null || !UserScope.matchesLogin(
          authenticatedUid: authenticatedUid,
          profileUid: match.docId,
          schoolId: school.id,
          accountCode: identifier,
          lecturer: match.lecturer,
          profile: data,
        )) {
          throw FirebaseAuthException(code: 'invalid-credential');
        }
        final scope = await OrgService.scopeFromAccountDoc(
          data, fallbackRole: match.lecturer ? UserScope.roleLecturer : UserScope.roleStudent,
        );
        final box = GetStorage();
        await box.write('role', match.lecturer ? 'lecture' : 'student');
        await box.write('schoolId', scope.schoolId);
        if (Get.isRegistered<UserSessionController>()) {
          Get.find<UserSessionController>().setRole(
            match.lecturer ? UserRole.lecturer : UserRole.student);
        }
        if (!kIsWeb) {
          NotificationService.initialize().catchError((Object error) {
            debugPrint('Notification setup skipped: $error');
          });
        }
        if (!mounted) return;
        completed = true;
        Get.offAllNamed(match.lecturer ? '/LectureNavigation' : '/StudentNavigation');
      }
    } on FirebaseAuthException catch (error) {
      if (!GoogleAccountService.cancelled(error.code)) {
        _feedback(authFailureMessageKey(error.code, localDemo: RestApiConfig.localDemo));
      }
    } on TimeoutException {
      _feedback(RestApiConfig.localDemo ? 'authLocalConnectionFailed' : 'authConnectionFailed');
    } on http.ClientException {
      _feedback(RestApiConfig.localDemo ? 'authLocalConnectionFailed' : 'authConnectionFailed');
    } on QrApiException catch (error) {
      _feedback((error.status ?? 0) >= 500 ? 'authLocalConnectionFailed' : 'authSchoolLoginFailed');
    } on FirebaseException catch (error) {
      _feedback(authFailureMessageKey(error.code, localDemo: RestApiConfig.localDemo));
    } catch (_) {
      _feedback('authSchoolLoginFailed');
    } finally {
      if (!completed && authenticatedUid != null && auth.currentUser?.uid == authenticatedUid) {
        try { await auth.signOut(); } catch (_) {}
        try { await _clearStoredScope(); } catch (_) {}
      }
      if (mounted) {
        _password.clear();
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _recover(SchoolInfo? school) async {
    if (_busy) return;
    await Get.toNamed('/RecoverPassword', arguments: school?.id);
  }

  Widget _header(AuthPalette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Align(alignment: Alignment.centerLeft, child: AuthBrandMark(size: 37)),
      const SizedBox(height: 12),
      Text('schoolLoginTitle'.tr, style: TextStyle(color: p.ink, fontSize: 25,
        height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -.8)),
      const SizedBox(height: 8),
      Text('schoolLoginSubtitle'.tr, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    SchoolInfo? selected;
    for (final s in _schools) {
      if (s.id == _school) selected = s;
    }
    final demo = selected != null && demoSchoolSupported(selected);
    final sso = selected != null && !demo && !RestApiConfig.localDemo &&
        schoolSsoSupported(selected);
    return PopScope(
      canPop: !_busy,
      child: AuthShell(
        v2Entry: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(p),
            const SizedBox(height: 22),
            Form(
              key: _form,
              child: AutofillGroup(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthSchoolField(
                    schools: _schools, selectedId: _school, enabled: !_busy,
                    loading: _schoolsLoading, errorKey: _schoolsErrorKey,
                    onRefresh: _loadCatalogue,
                    onChanged: (id) {
                      if (_busy) return;
                      setState(() {
                        _school = id ?? '';
                        _identifier.clear();
                        _password.clear();
                        _messageKey = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  if (sso)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        profileText(
                          'Bạn sẽ được chuyển sang trang xác thực của trường.',
                          'Continue to the school identity provider.',
                        ),
                        style: TextStyle(color: p.muted, fontSize: 13, height: 1.5),
                      ),
                    )
                  else ...[
                    AuthTextField(
                      controller: _identifier,
                      enabled: !_busy,
                      label: 'authSchoolUsername'.tr,
                      hint: 'authSchoolUsernameHint'.tr,
                      keyboard: demo ? TextInputType.number : TextInputType.text,
                      autofill: const [AutofillHints.username],
                      onChanged: (_) => _clearFeedback(),
                      validate: (v) => demo && !RegExp(r'^\d{10}$').hasMatch(v.trim())
                          ? 'authSchoolUsernameInvalid'.tr : null,
                    ),
                    const SizedBox(height: 14),
                    AuthPasswordField(
                      controller: _password,
                      enabled: !_busy,
                      label: 'password'.tr,
                      hint: 'passwordHint'.tr,
                      onChanged: (_) => _clearFeedback(),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) {
                        final s = selected;
                        if (!_busy && s != null) _signIn(s);
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        key: const Key('school-forgot-password'),
                        onPressed: _busy ? null : () => _recover(selected),
                        style: TextButton.styleFrom(
                          foregroundColor: p.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text('forgotPassword'.tr, style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                  if (_messageKey != null) ...[
                    const SizedBox(height: 4),
                    AuthInlineFeedback(
                      key: const Key('school-sign-in-feedback'),
                      message: _messageKey!.tr, success: _success,
                      onDismiss: _clearFeedback,
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('school-sign-in-submit'),
                    onPressed: _busy ? null : () {
                      final s = selected;
                      if (s == null) {
                        _form.currentState?.validate();
                        return;
                      }
                      _signIn(s);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.button, foregroundColor: Colors.white,
                      disabledBackgroundColor: p.border,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    child: _busy
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text('signIn'.tr, style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14)),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('schoolLoginPersonalHint'.tr,
                        style: TextStyle(color: p.muted, fontSize: 13)),
                      TextButton(
                        key: const Key('school-to-personal'),
                        onPressed: _busy ? null : () => Get.offNamed('/AccountSignIn'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text('schoolLoginPersonalLink'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                    ],
                  ),
                ],
              )),
            ),
          ],
        ),
      ),
    );
  }
}
