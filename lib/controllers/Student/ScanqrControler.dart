import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_attendly/services/SessionAttendanceService.dart';
import 'package:qr_attendly/utils/CustomeScandialog.dart';
import 'package:qr_attendly/utils/session_attendance_window.dart';

class QRScanController extends GetxController {
  final MobileScannerController scannerController = MobileScannerController();
  final LocationSettings locationSettings = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 100,
  );

  var isFlashOn = false.obs;
  var isImagePickerActive = false.obs;
  var isQRCodeScanned = false.obs;

  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  void toggleFlash() {
    isFlashOn.value = !isFlashOn.value;
    scannerController.toggleTorch();
  }

  void switchCamera() {
    scannerController.switchCamera();
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  Set<String> _studentMaLHPs(Map<String, dynamic> data) {
    final result = <String>{};
    void add(dynamic raw) {
      if (raw == null) return;
      if (raw is List) {
        for (final item in raw) {
          add(item);
        }
        return;
      }
      for (final part in raw.toString().split(RegExp(r'[,;\s]+'))) {
        final value = part.trim();
        if (value.isNotEmpty) result.add(value);
      }
    }

    add(data['maLHP']);
    add(data['maLHPs']);
    return result;
  }

  Future<void> handleQRScan(BarcodeCapture capture) async {
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty || isQRCodeScanned.value ||
        !scannerController.value.hasCameraPermission||scannerController.value.error!=null) return;

    isQRCodeScanned.value = true;
    String? scannedCode = barcodes.first.rawValue;
    var loadingShown = false;

    try {
      if (scannedCode == null) throw Exception('errScanQrEmpty'.tr);

      // 🔐 Check location permission
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          throw Exception('errScanLocPerm'.tr);
        }
      }

      if (permission == LocationPermission.deniedForever) {
        throw Exception('errScanLocPermPermanently'.tr);
      }

      final qrData = jsonDecode(scannedCode) as Map<String, dynamic>;
      final String sessionId = (qrData['sessionId'] ?? '').toString().trim();
      final DateTime expiration =
          DateTime.tryParse((qrData['expirationTime'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final double qrLatitude = _toDouble(qrData['latitude']);
      final double qrLongitude = _toDouble(qrData['longitude']);

      ScanDialog.showLoading();
      loadingShown = true;

      if (DateTime.now().isAfter(expiration)) {
        throw Exception('errQrExpired'.tr);
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: locationSettings,
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw Exception('errUnableGetLocation'.tr),
      );

      // Session QR codes issued without GPS have (0, 0) coordinates and skip
      // the distance check; legacy QR codes always carry a location.
      final bool hasQrLocation = qrLatitude != 0 || qrLongitude != 0;
      double? distance;
      if (hasQrLocation) {
        distance = Geolocator.distanceBetween(
          qrLatitude,
          qrLongitude,
          position.latitude,
          position.longitude,
        );
        if (distance > 100) {
          throw Exception(
            'msgTooFarAway'.trArgs([distance.toStringAsFixed(2)]),
          );
        }
      }

      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        throw Exception('errMustSignInToScan'.tr);
      }

      final studentId = currentUser.uid;

      final studentDoc =
          await firestore.collection('students').doc(studentId).get();
      if (!studentDoc.exists) throw Exception('errStudentRecordNotFound'.tr);

      final studentData = studentDoc.data() ?? const <String, dynamic>{};
      final studentName = (studentData['name'] ?? 'msgUnknown'.tr).toString();

      if (sessionId.isNotEmpty) {
        await _markSessionAttendance(
          qrData,
          studentId: studentId,
          studentName: studentName,
          studentData: studentData,
          distance: distance,
        );
      } else {
        await _markModuleAttendance(
          qrData,
          studentId: studentId,
          studentName: studentName,
          studentCourse: (studentData['course'] ?? '').toString(),
          distance: distance ?? 0,
        );
      }
    } catch (e) {
      String msg = e.toString().replaceFirst('Exception: ', '');
      if (msg.isEmpty) msg = 'errSomethingWrong'.tr;

      if (loadingShown) {
        ScanDialog.showResult(success: false, message: msg);
      } else {
        Get.snackbar(
          'errorTitle'.tr,
          msg,
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      Future.delayed(const Duration(seconds: 2), () {
        isQRCodeScanned.value = false;
      });
    }
  }

  /// Session-linked QR: the QR carries session id + date + class code.
  Future<void> _markSessionAttendance(
    Map<String, dynamic> qrData, {
    required String studentId,
    required String studentName,
    required Map<String, dynamic> studentData,
    double? distance,
  }) async {
    final sessionId = (qrData['sessionId'] ?? '').toString().trim();
    final sessionDate = (qrData['sessionDate'] ?? '').toString().trim();
    final maLop = (qrData['maLop'] ?? '').toString().trim();
    final maLHP = (qrData['maLHP'] ?? '').toString().trim();

    final today = SessionAttendanceWindow.formatDate(DateTime.now());
    if (sessionDate != today) {
      throw Exception(
        'errSessionQrWrongDay'.trArgs([sessionDate.isEmpty ? '?' : sessionDate]),
      );
    }

    final studentMaLop =
        (studentData['maLop'] ??
                studentData['className'] ??
                studentData['lop'] ??
                '')
            .toString()
            .trim();
    final studentLhps = _studentMaLHPs(studentData);
    final belongs =
        (maLop.isNotEmpty && studentMaLop == maLop) ||
        (maLHP.isNotEmpty && studentLhps.contains(maLHP));
    if (!belongs) {
      throw Exception(
        'errNotInSessionClass'.trArgs([maLop.isEmpty ? '?' : maLop]),
      );
    }

    final docId = SessionAttendance.docId(sessionId, sessionDate);
    try {
      await SessionAttendanceService.markStudent(
        docId: docId,
        studentUid: studentId,
        studentName: studentName,
        distance: distance,
      );
    } on SessionAttendanceException catch (e) {
      switch (e.code) {
        case 'notFound':
          throw Exception('errSessionAttendanceNotOpen'.tr);
        case 'closed':
          throw Exception('errSessionAttendanceClosed'.tr);
        case 'alreadyMarked':
          throw Exception('msgAlreadySignedSession'.tr);
        default:
          throw Exception('errSomethingWrong'.tr);
      }
    }

    ScanDialog.showResult(
      success: true,
      message: 'msgSessionAttendanceMarked'.trArgs([sessionDate]),
    );
  }

  /// Legacy module-based attendance flow (kept so existing QR data keeps
  /// working).
  Future<void> _markModuleAttendance(
    Map<String, dynamic> qrData, {
    required String studentId,
    required String studentName,
    required String studentCourse,
    required double distance,
  }) async {
    final String course = (qrData['course'] ?? '').toString();
    final String module = (qrData['module'] ?? '').toString();

    if (studentCourse != course) {
      throw Exception('errNotRegisteredCourse'.trArgs([course]));
    }

    final courseQuery = await firestore
        .collection('courses')
        .where('name', isEqualTo: course)
        .limit(1)
        .get();

    if (courseQuery.docs.isEmpty) throw Exception('errCourseNotFound'.tr);
    final courseDoc = courseQuery.docs.first;

    final moduleQuery = await courseDoc.reference
        .collection('modules')
        .where('name', isEqualTo: module)
        .limit(1)
        .get();

    if (moduleQuery.docs.isEmpty) throw Exception('errModuleNotFound'.tr);
    final moduleDoc = moduleQuery.docs.first;

    final attendanceCollection = moduleDoc.reference.collection('attendance');

    final todayId =
        "att_${DateTime.now().toLocal().toString().split(' ')[0].replaceAll('-', '')}";
    final attendanceRef = attendanceCollection.doc(todayId);

    final attendanceSnap = await attendanceRef.get();
    final existingStudents = attendanceSnap.data()?['students'] ?? {};
    if (existingStudents.containsKey(studentId)) {
      throw Exception('msgAlreadySignedToday'.tr);
    }

    // ✅ Mark today's attendance
    await attendanceRef.set({
      'createdOn': FieldValue.serverTimestamp(),
      'students': {
        studentId: {
          'name': studentName,
          'lastUpdated': FieldValue.serverTimestamp(),
        },
      },
    }, SetOptions(merge: true));

    // ✅ Recalculate accurate summary
    final allAttendanceDocs = await attendanceCollection.get();

    int totalClasses = allAttendanceDocs.docs.length;
    int attendedCount =
        allAttendanceDocs.docs.where((doc) {
          final studentsMap = doc.data()['students'] ?? {};
          return studentsMap.containsKey(studentId);
        }).length;

    double newPercentage =
        totalClasses == 0 ? 0 : (attendedCount / totalClasses) * 100;

    final summaryRef = moduleDoc.reference
        .collection('attendance_summary')
        .doc(studentId);

    await summaryRef.set({
      'name': studentName,
      'attended': attendedCount,
      'totalClasses': totalClasses,
      'percentage': newPercentage,
      'lastUpdated': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    ScanDialog.showResult(
      success: true,
      message: 'msgAttendanceMarkedWithin'.trArgs([
        '${distance.toStringAsFixed(2)}m',
      ]),
    );
  }

  Future<void> pickImageFromGallery() async {
    if (isImagePickerActive.value||!scannerController.value.hasCameraPermission||
        scannerController.value.error!=null) return;

    isImagePickerActive.value = true;

    try {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (image != null) {
        final capture = await scannerController.analyzeImage(image.path);
        if (capture != null && capture.barcodes.isNotEmpty) {
          handleQRScan(capture);
        } else {
          ScanDialog.showResult(success: false, message: 'errNoQrFound'.tr);
        }
      }
    } catch (_) {
      ScanDialog.showResult(
        success: false,
        message: 'errFailedProcessImage'.tr,
      );
    } finally {
      isImagePickerActive.value = false;
    }
  }

  @override
  void onClose() {
    scannerController.dispose();
    super.onClose();
  }
}
