import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/LecturerDirectoryService.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/services/SemesterService.dart';
import 'package:qr_attendly/utils/schedule_import_parser.dart';
import 'package:qr_attendly/utils/showAlert.dart';

class ImportSchedule extends StatefulWidget {
  const ImportSchedule({super.key});

  @override
  State<ImportSchedule> createState() => _ImportScheduleState();
}

class _ImportScheduleState extends State<ImportSchedule> {
  final TextEditingController _inputController = TextEditingController();
  final SemesterController _semesterController = Get.find<SemesterController>();

  ScheduleImportResult? _result;
  bool _importing = false;
  bool _reusing = false;
  String? _fileName;
  String? _notice;
  String? _success;
  UserScope? _scope;
  int _matchedCount = 0;
  List<String> _unmatchedLecturers = [];

  /// Only staff (giáo vụ) and school admins may change the timetable.
  bool get _canManage => _scope?.isStaff ?? false;

  @override
  void initState() {
    super.initState();
    _loadScope();
  }

  Future<void> _loadScope() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted) {
        setState(() => _scope = const UserScope(role: UserScope.roleStudent));
      }
      return;
    }
    final scope = await OrgService.resolveScope(uid);
    if (mounted) setState(() => _scope = scope);
  }

  static const String _sampleCsv =
      'maLHP,tenMon,giangVien,stc,maLop,thu,tietBatDau,tietKetThuc,phongHoc,tuanBatDau,tuanKetThuc,tuanChanLe\n'
      '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,2,1,2,4T.11.1,1,19,all\n'
      '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,5,3,5,A4.26,1,19,all\n'
      '261105032805,Kiến trúc hướng dịch vụ,ThS.Võ Thị Mỹ,2,CNTT46D,5,6,7,4T.11.1,1,19,all';

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'tsv', 'txt', 'html', 'htm'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        showAlert('errorTitle'.tr, 'fileReadError'.tr, Colors.red);
        return;
      }
      final content = utf8.decode(bytes, allowMalformed: true);
      setState(() {
        _inputController.text = content;
        _fileName = file.name;
        _result = null;
        _notice = null;
        _success = null;
      });
    } catch (error) {
      showAlert('errorTitle'.tr, '${'fileReadError'.tr}: $error', Colors.red);
    }
  }

  void _insertSample() {
    setState(() {
      _inputController.text = _sampleCsv;
      _fileName = null;
      _result = null;
      _notice = null;
      _success = null;
    });
  }

  Future<void> _pasteFromClipboard() async {
    String text;
    try {
      // On web, reading the clipboard can stay pending when the browser
      // denies permission, so time it out and tell the user to press Ctrl+V.
      final data = await Clipboard.getData(
        Clipboard.kTextPlain,
      ).timeout(const Duration(seconds: 2));
      text = data?.text?.trim() ?? '';
    } catch (_) {
      setState(() {
        _notice = 'clipboardReadError'.tr;
        _success = null;
      });
      return;
    }
    if (text.isEmpty) {
      setState(() {
        _notice = 'clipboardEmpty'.tr;
        _success = null;
      });
      return;
    }
    _inputController.text = text;
    setState(() {
      _fileName = null;
      _result = null;
      _notice = null;
      _success = null;
    });
    _parse();
  }

  void _clearInput() {
    setState(() {
      _inputController.clear();
      _fileName = null;
      _result = null;
      _notice = null;
      _success = null;
    });
  }

  Future<void> _parse() async {
    FocusScope.of(context).unfocus();
    final sem = _semesterController.config.value;
    final schoolId = _semesterController.schoolId.value;
    final parsed = ScheduleImportParser.parse(_inputController.text);
    // Imported sessions always belong to the active semester of this school.
    var sessions = parsed.sessions.map((s) => s.forSemester(sem)).toList();

    // Auto-fill the lecturer code (maGV) by matching the printed lecturer
    // names with the lecturer account directory, and tag each session with
    // its class' faculty from the class catalogue.
    var matched = 0;
    var unmatched = <String>[];
    if (sessions.isNotEmpty) {
      try {
        final directory = await LecturerDirectoryService.fetchAll(
          schoolId: schoolId,
        );
        sessions = LecturerDirectoryService.autoFillMaGV(sessions, directory);
      } catch (error) {
        debugPrint('Lecturer directory lookup failed: $error');
      }
      Map<String, String> classFaculty = const {};
      try {
        classFaculty = await OrgService.classFacultyMap(schoolId: schoolId);
      } catch (error) {
        debugPrint('Class catalogue lookup failed: $error');
      }
      sessions = sessions.map((s) {
        final facultyId =
            s.facultyId.isNotEmpty
                ? s.facultyId
                : (classFaculty[s.maLop.trim()] ?? '');
        return s.copyWith(schoolId: schoolId, facultyId: facultyId);
      }).toList();
      matched = sessions.where((s) => s.maGV.trim().isNotEmpty).length;
      unmatched =
          sessions
              .where(
                (s) => s.maGV.trim().isEmpty && s.giangVien.trim().isNotEmpty,
              )
              .map((s) => s.giangVien.trim())
              .toSet()
              .toList();
    }
    if (!mounted) return;
    final result = ScheduleImportResult(
      sessions: sessions,
      errors: parsed.errors,
    );
    setState(() {
      _result = result;
      _matchedCount = matched;
      _unmatchedLecturers = unmatched;
      _notice = null;
      _success = null;
    });
  }

  Future<void> _import() async {
    final result = _result;
    if (result == null || result.sessions.isEmpty || _importing) return;
    if (!_canManage) {
      setState(() => _notice = 'importStaffOnly'.tr);
      return;
    }

    setState(() => _importing = true);
    try {
      final firestore = FirebaseFirestore.instance;
      const chunkSize = 400;
      final sessions = result.sessions;
      for (var i = 0; i < sessions.length; i += chunkSize) {
        final end =
            (i + chunkSize) > sessions.length ? sessions.length : i + chunkSize;
        final batch = firestore.batch();
        for (final session in sessions.sublist(i, end)) {
          batch.set(
            firestore.collection('schedule_sessions').doc(session.id),
            session.toMap(),
          );
        }
        await batch.commit();
      }
      // Keep the class catalogue in sync (class code → faculty) so future
      // imports and student sign-ups inherit the right faculty.
      try {
        await OrgService.ensureClassesFromSessions(
          sessions,
          schoolId: _semesterController.schoolId.value,
        );
      } catch (error) {
        debugPrint('Class catalogue update skipped: $error');
      }
      if (!mounted) return;
      showAlert(
        'successTitle'.tr,
        '${'importSuccess'.tr}: ${sessions.length}',
        Colors.green,
      );
      setState(() {
        _result = null;
        _inputController.clear();
        _fileName = null;
        _success =
            '${'importSuccess'.tr}: ${sessions.length} · ${_semesterController.config.value.label}';
      });
    } catch (error) {
      if (!mounted) return;
      showAlert(
        'errorTitle'.tr,
        '${'importFailed'.tr}: $error',
        Colors.red,
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    final result = _result;
    final locked = _importing || !_canManage;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'importSchedule'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _semesterCard(theme),
            if (_scope != null && !_canManage) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.orange.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: Colors.orange.shade800,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'importStaffOnly'.tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.orange.shade900,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              color: theme.onSecondary,
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline, color: Colors.blue),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'importIntro'.tr,
                            style: const TextStyle(fontSize: 13.5, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _stepRow(1, 'importStep1'.tr),
                    _stepRow(2, 'importStep2'.tr),
                    _stepRow(3, 'importStep3'.tr),
                    const SizedBox(height: 8),
                    Text(
                      'importColumnsHint'.tr,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: locked ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste),
                label: Text('pasteClipboard'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: locked ? null : _pickFile,
                  icon: const Icon(Icons.upload_file),
                  label: Text('pickFile'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2563EB),
                    side: BorderSide(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.5),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: locked ? null : _insertSample,
                  icon: const Icon(Icons.playlist_add),
                  label: Text('insertSample'.tr),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF2563EB),
                  ),
                ),
                if (_inputController.text.isNotEmpty)
                  TextButton.icon(
                    onPressed: locked ? null : _clearInput,
                    icon: const Icon(Icons.clear),
                    label: Text('clearInput'.tr),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade700,
                    ),
                  ),
              ],
            ),
            if (_success != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.green.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: Colors.green,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _success!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_notice != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _notice!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_fileName != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _fileName!,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _inputController,
              minLines: 8,
              maxLines: 14,
              onChanged: (_) => setState(() {
                _notice = null;
                _success = null;
              }),
              style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: 'inputLabel'.tr,
                hintText: 'inputHint'.tr,
                alignLabelWithHint: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: locked ? null : _parse,
                icon: const Icon(Icons.search),
                label: Text('parseInput'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            if (result != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.check_circle, color: Colors.green),
                    label: Text(
                      '${'validSessions'.tr}: ${result.sessions.length}',
                    ),
                  ),
                  if (result.errors.isNotEmpty)
                    Chip(
                      avatar: const Icon(Icons.error, color: Colors.red),
                      label: Text(
                        '${'errorsLabel'.tr}: ${result.errors.length}',
                      ),
                    ),
                  if (result.sessions.isNotEmpty && _matchedCount > 0)
                    Chip(
                      avatar: const Icon(
                        Icons.badge_outlined,
                        color: Colors.green,
                      ),
                      label: Text(
                        'importMatchedLecturers'.trArgs([
                          '$_matchedCount',
                          '${result.sessions.length}',
                        ]),
                      ),
                    ),
                ],
              ),
              if (result.errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final error in result.errors)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            error,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.red,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (_unmatchedLecturers.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.person_search_outlined,
                        size: 18,
                        color: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'importUnmatchedLecturers'.trArgs([
                            _unmatchedLecturers.join(', '),
                          ]),
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (result.sessions.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'noValidSessions'.tr,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'importEmptyTip'.tr,
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                    ],
                  ),
                )
              else ...[
                Text(
                  '${'validSessions'.tr} · ${result.sessions.length}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                for (final session in result.sessions)
                  _previewCard(session, theme),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: locked ? null : _import,
                    icon: _importing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_alt),
                    label: Text(
                      _importing
                          ? '...'
                          : '${'importSessions'.tr} (${result.sessions.length})',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green[700],
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime d) {
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  Widget _semesterCard(ColorScheme theme) {
    return Obx(() {
      final sem = _semesterController.config.value;
      final busy = _importing || _reusing || !_canManage;
      return Card(
        color: theme.onSecondary,
        elevation: 1,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.event_note, color: Color(0xFF2563EB)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'currentSemester'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sem.label,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : _openSemesterDialog,
                    icon: const Icon(Icons.edit_calendar, size: 18),
                    label: Text('changeSemester'.tr),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF2563EB),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${'semesterStart'.tr}: ${sem.startDateLabel} · '
                '${'semesterWeeks'.tr}: ${sem.totalWeeks}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: theme.onSurface.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _openReuseDialog,
                  icon: _reusing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.replay, size: 18),
                  label: Text('reusePreviousTimetable'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2563EB),
                    side: BorderSide(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Future<void> _openSemesterDialog() async {
    if (!_canManage) return;
    final current = _semesterController.config.value;
    final hocKyOptions = <String>['HK1', 'HK2', 'HK3'];
    if (!hocKyOptions.contains(current.hocKy)) hocKyOptions.add(current.hocKy);
    var hocKy = current.hocKy;
    final namHocCtrl = TextEditingController(text: current.namHoc);
    final weeksCtrl = TextEditingController(text: '${current.totalWeeks}');
    var startDate = current.startDate;
    String? error;
    var saving = false;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> pickDate() async {
              final first = DateTime(2020);
              final last = DateTime(2045, 12, 31);
              final initial = startDate.isBefore(first)
                  ? first
                  : (startDate.isAfter(last) ? last : startDate);
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: first,
                lastDate: last,
                builder: (ctx, child) {
                  final theme = Theme.of(ctx);
                  return Theme(
                    data: theme.copyWith(
                      colorScheme: theme.colorScheme.copyWith(
                        primary: const Color(0xFF2563EB),
                        onPrimary: Colors.white,
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked != null) {
                setDialogState(
                  () => startDate = DateTime(picked.year, picked.month, picked.day),
                );
              }
            }

            Future<void> submit() async {
              if (saving) return;
              final namHoc = namHocCtrl.text.trim();
              final weeks = int.tryParse(weeksCtrl.text.trim());
              if (namHoc.isEmpty) {
                setDialogState(() => error = 'schoolYear'.tr);
                return;
              }
              if (weeks == null || weeks < 1 || weeks > 30) {
                setDialogState(() => error = 'semesterWeeks'.tr);
                return;
              }
              setDialogState(() {
                saving = true;
                error = null;
              });
              try {
                await _semesterController.saveSemester(
                  SemesterConfig(
                    hocKy: hocKy,
                    namHoc: namHoc,
                    startDate: startDate,
                    totalWeeks: weeks,
                  ),
                );
                if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
              } catch (e) {
                setDialogState(() {
                  saving = false;
                  error = 'semesterSaveFailed'.trArgs(['$e']);
                });
              }
            }

            return AlertDialog(
              title: Text('changeSemester'.tr),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: hocKy,
                      decoration: InputDecoration(
                        labelText: 'semesterName'.tr,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final k in hocKyOptions)
                          DropdownMenuItem(value: k, child: Text(k)),
                      ],
                      onChanged: saving
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() => hocKy = v);
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: namHocCtrl,
                      enabled: !saving,
                      decoration: InputDecoration(
                        labelText: 'schoolYear'.tr,
                        hintText: '2026-2027',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: saving ? null : pickDate,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'semesterStart'.tr,
                          border: const OutlineInputBorder(),
                          suffixIcon: const Icon(Icons.calendar_today, size: 18),
                        ),
                        child: Text(_formatDate(startDate)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: weeksCtrl,
                      enabled: !saving,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'semesterWeeks'.tr,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          error!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.grey.shade700,
                  ),
                  child: Text('cancel'.tr),
                ),
                ElevatedButton(
                  onPressed: saving ? null : submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text('save'.tr),
                ),
              ],
            );
          },
        );
      },
    );
    namHocCtrl.dispose();
    weeksCtrl.dispose();
    if (saved == true && mounted) {
      final next = _semesterController.config.value;
      setState(() {
        _notice = null;
        _result = null;
        _success = 'semesterSaved'.trArgs([next.label]);
      });
    }
  }

  Future<void> _openReuseDialog() async {
    if (_reusing || _importing || !_canManage) return;
    final target = _semesterController.config.value;
    final schoolId = _semesterController.schoolId.value;
    List<ScheduleSession> all;
    setState(() {
      _reusing = true;
      _notice = null;
      _success = null;
    });
    try {
      all = await SemesterService.fetchAllSessions(schoolId: schoolId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _reusing = false;
          _notice = 'reuseFailed'.trArgs(['$e']);
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _reusing = false);

    final sources = SemesterService.semestersOf(all)
        .where((s) => !(s.hocKy == target.hocKy && s.namHoc == target.namHoc))
        .toList();
    if (sources.isEmpty) {
      setState(() => _notice = 'reuseNoSource'.tr);
      return;
    }

    var source = sources.last;
    var busy = false;
    String? error;

    final copied = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final count = SemesterService.countSessionsOf(all, source);

            Future<void> confirm() async {
              if (busy) return;
              if (count == 0) {
                setDialogState(() => error = 'reuseEmptySource'.tr);
                return;
              }
              setDialogState(() {
                busy = true;
                error = null;
              });
              try {
                final n = await SemesterService.reuseTimetable(
                  from: source,
                  to: target,
                  allSessions: all,
                  schoolId: schoolId,
                );
                if (dialogContext.mounted) Navigator.of(dialogContext).pop(n);
              } catch (e) {
                setDialogState(() {
                  busy = false;
                  error = 'reuseFailed'.trArgs(['$e']);
                });
              }
            }

            return AlertDialog(
              title: Text('reuseConfirmTitle'.tr),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<SemesterConfig>(
                      initialValue: source,
                      decoration: InputDecoration(
                        labelText: 'reuseSource'.tr,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final s in sources)
                          DropdownMenuItem(
                            value: s,
                            child: Text(
                              '${s.label} (${SemesterService.countSessionsOf(all, s)})',
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  source = v;
                                  error = null;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'reuseConfirmBody'.trArgs([
                        '$count',
                        source.label,
                        target.label,
                        target.label,
                      ]),
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          error!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.grey.shade700,
                  ),
                  child: Text('cancel'.tr),
                ),
                ElevatedButton(
                  onPressed: busy ? null : confirm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text('reuseAction'.tr),
                ),
              ],
            );
          },
        );
      },
    );

    if (copied != null && mounted) {
      setState(() {
        _notice = null;
        _success = 'reuseSuccess'.trArgs(['$copied', target.label]);
      });
    }
  }

  Widget _stepRow(int number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFF2563EB),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewCard(ScheduleSession s, ColorScheme theme) {
    return Card(
      color: theme.onSecondary,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tenMon,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 3),
            Text(
              '${Timetable.weekdayLabel(s.thu)} · ${s.tietLabel} (${s.thoiGianLabel}) · ${s.phongHoc}',
              style: const TextStyle(fontSize: 12.5),
            ),
            Text(
              '${s.maLop} · ${s.giangVien} · ${s.maLHP} · ${s.tuanLabel}',
              style: TextStyle(
                fontSize: 12,
                color: theme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color:
                    (s.maGV.isNotEmpty ? Colors.green : Colors.orange)
                        .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                s.maGV.isNotEmpty
                    ? 'maGvMatchedTag'.trArgs([s.maGV])
                    : 'maGvUnmatchedTag'.tr,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color:
                      s.maGV.isNotEmpty
                          ? Colors.green.shade700
                          : Colors.orange.shade800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
