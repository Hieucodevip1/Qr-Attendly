import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/GenerateQrCodeData.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/services/SessionAttendanceService.dart';
import 'package:qr_attendly/utils/session_attendance_window.dart';

/// Opens attendance for one timetable session on one date: generates the QR
/// code bound to session id + date + class code and streams the students who
/// checked in.
class SessionQrController extends GetxController {
  late ScheduleSession session;
  late DateTime date;

  final List<int> durations = const [5, 10, 15, 30];
  var durationMinutes = 10.obs;
  var generatedText = ''.obs;
  var remainingTime = ''.obs;
  var isGenerating = false.obs;
  var error = ''.obs;
  var geoWarning = ''.obs;
  var docId = ''.obs;
  var attendance = Rxn<SessionAttendance>();
  var lecturerName = ''.obs;
  var now = DateTime.now().obs;

  String lecturerUid = '';
  QRCode? currentQr;
  Timer? _ticker;
  Timer? _clock;
  StreamSubscription<SessionAttendance?>? _docSub;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args is Map && args['session'] is ScheduleSession) {
      session = args['session'] as ScheduleSession;
      date = args['date'] is DateTime
          ? args['date'] as DateTime
          : DateTime.now();
    } else {
      session = const ScheduleSession(
        id: '',
        maLHP: '',
        tenMon: '',
        maLop: '',
        thu: 2,
        tietBatDau: 1,
        tietKetThuc: 1,
        phongHoc: '',
        giangVien: '',
      );
      date = DateTime.now();
    }
    lecturerUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    _loadLecturerName();

    final id = SessionAttendance.docId(
      session.id,
      SessionAttendance.dateKey(date),
    );
    docId.value = id;
    _subscribeDoc(id);
    _clock = Timer.periodic(
      const Duration(seconds: 20),
      (_) => now.value = DateTime.now(),
    );
  }

  Future<void> _loadLecturerName() async {
    if (lecturerUid.isEmpty) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('lectures')
          .doc(lecturerUid)
          .get();
      lecturerName.value = (snap.data()?['name'] ?? '').toString().trim();
    } catch (error) {
      debugPrint('Failed to load lecturer name: $error');
    }
  }

  String get dateLabel {
    final d = date;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  SessionWindowStatus get windowStatus =>
      SessionAttendanceWindow.status(session, date, now.value);

  bool get windowOpen => windowStatus == SessionWindowStatus.open;

  String get windowHint {
    switch (windowStatus) {
      case SessionWindowStatus.open:
        return '';
      case SessionWindowStatus.notYet:
        final opens = SessionAttendanceWindow.opensAt(session, date);
        return 'sessionAttendanceOpensAt'.trArgs([
          '${opens.hour.toString().padLeft(2, '0')}:${opens.minute.toString().padLeft(2, '0')} · $dateLabel',
        ]);
      case SessionWindowStatus.ended:
        return 'sessionAttendanceEnded'.tr;
      case SessionWindowStatus.wrongDay:
        return 'sessionAttendanceOnlyOnDay'.trArgs([dateLabel]);
    }
  }

  Future<Position?> _tryLocate() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 100,
        ),
      ).timeout(const Duration(seconds: 8));
    } catch (error) {
      debugPrint('Location unavailable: $error');
      return null;
    }
  }

  Future<void> generateQr() async {
    if (isGenerating.value) return;
    if (session.id.isEmpty) {
      error.value = 'errSomethingWrong'.tr;
      return;
    }
    if (!windowOpen) {
      error.value = windowHint;
      return;
    }
    error.value = '';
    isGenerating.value = true;
    try {
      // Location is best effort here: when GPS is unavailable the QR is still
      // issued with (0, 0) and students skip the distance check.
      final position = await _tryLocate();
      geoWarning.value = position == null ? 'sessionGeoUnavailable'.tr : '';

      final now = DateTime.now();
      final expiry = now.add(Duration(minutes: durationMinutes.value));
      final qrId = 'Ses_${session.id}_${now.millisecondsSinceEpoch}';
      final qr = QRCode(
        lectureId: qrId,
        course: session.maLop,
        module: session.tenMon,
        dateCreated: now.toString(),
        expirationTime: expiry,
        secrecyCode: 'secret_${now.millisecondsSinceEpoch}',
        latitude: position?.latitude ?? 0,
        longitude: position?.longitude ?? 0,
        sessionId: session.id,
        sessionDate: SessionAttendanceWindow.formatDate(date),
        maLop: session.maLop,
        maLHP: session.maLHP,
        schoolId: session.schoolId,
      );
      final id = await SessionAttendanceService.openSession(
        session: session,
        date: date,
        expiresAt: expiry,
        lecturerUid: lecturerUid,
        qrId: qrId,
      );
      currentQr = qr;
      docId.value = id;
      generatedText.value = jsonEncode(qr.toMap());
      _subscribeDoc(id);
      _startTicker(expiry);
    } catch (e) {
      error.value = '${'sessionQrFailed'.tr}: $e';
    } finally {
      isGenerating.value = false;
    }
  }

  void _subscribeDoc(String id) {
    _docSub?.cancel();
    _docSub = SessionAttendanceService.watchDoc(id).listen(
      (value) => attendance.value = value,
      onError: (_) {},
    );
  }

  void _startTicker(DateTime expiry) {
    _ticker?.cancel();
    _updateRemaining(expiry);
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_updateRemaining(expiry)) timer.cancel();
    });
  }

  bool _updateRemaining(DateTime expiry) {
    final remaining = expiry.difference(DateTime.now());
    if (remaining.isNegative) {
      remainingTime.value = 'qrExpired'.tr;
      return true;
    }
    final minutes = remaining.inMinutes;
    final seconds = remaining.inSeconds % 60;
    remainingTime.value = '$minutes:${seconds.toString().padLeft(2, '0')}';
    return false;
  }

  Future<void> closeAttendance() async {
    if (docId.value.isEmpty) return;
    error.value = '';
    try {
      await SessionAttendanceService.closeSession(docId.value);
      generatedText.value = '';
      _ticker?.cancel();
      remainingTime.value = '';
    } catch (e) {
      error.value = '${'sessionCloseFailed'.tr}: $e';
    }
  }

  @override
  void onClose() {
    _clock?.cancel();
    _ticker?.cancel();
    _docSub?.cancel();
    super.onClose();
  }
}
