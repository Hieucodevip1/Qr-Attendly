import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/SessionQrController.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Lecturer screen for session-linked QR attendance.
class SessionQr extends StatelessWidget {
  final SessionQrController controller = Get.find<SessionQrController>();

  SessionQr({super.key});

  String _hhmm(DateTime? d) => d == null
      ? ''
      : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'sessionAttendanceTitle'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Obx(() {
          // Read observables eagerly so Obx tracks them.
          final generated = controller.generatedText.value.isNotEmpty;
          final att = controller.attendance.value;
          final closed = att?.closed == true;
          final windowOpen = controller.windowOpen;
          final errorText = controller.error.value;
          final geoWarning = controller.geoWarning.value;
          final generating = controller.isGenerating.value;
          final remaining = controller.remainingTime.value;
          controller.now.value; // rebuild when the clock ticks
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sessionCard(theme, windowOpen),
              const SizedBox(height: 12),
              if (errorText.isNotEmpty) ...[
                _banner(Colors.red, Icons.error_outline, errorText),
                const SizedBox(height: 10),
              ],
              if (generated) ...[
                _countdown(remaining),
                const SizedBox(height: 12),
                Center(child: _qrCard()),
                const SizedBox(height: 12),
                _infoCard(theme, att),
                if (geoWarning.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _banner(
                    Colors.orange.shade800,
                    Icons.location_off_outlined,
                    geoWarning,
                  ),
                ],
                const SizedBox(height: 12),
                _studentsCard(theme, att),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: controller.closeAttendance,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text('sessionCloseAttendance'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        side: BorderSide(color: Colors.red.shade300),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: generating ? null : controller.generateQr,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text('sessionRegenerateQr'.tr),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF2563EB),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                _setupCard(theme, att, closed, windowOpen, generating),
                if (att != null) ...[
                  const SizedBox(height: 12),
                  _studentsCard(theme, att),
                ],
              ],
            ],
          );
        }),
      ),
    );
  }

  Widget _sessionCard(ColorScheme theme, bool windowOpen) {
    final s = controller.session;
    return Card(
      color: theme.onSecondary,
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tenMon,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            _row(Icons.schedule_outlined, '${s.thuLabel} · ${s.tietLabel} (${s.thoiGianLabel})'),
            _row(Icons.meeting_room_outlined, s.phongHoc),
            _row(
              Icons.groups_outlined,
              [
                if (s.maLop.isNotEmpty) s.maLop,
                if (s.nhom.isNotEmpty) 'groupLabel'.trArgs([s.nhom]),
                if (s.maLHP.isNotEmpty) s.maLHP,
              ].join(' · '),
            ),
            _row(
              Icons.event_outlined,
              '${controller.dateLabel} · ${s.tietLabel}',
            ),
            if (s.giangVien.isNotEmpty)
              _row(
                Icons.person_outline,
                [
                  s.giangVien,
                  if (s.maGV.isNotEmpty) '(${s.maGV})',
                ].join(' '),
              ),
            const SizedBox(height: 6),
            if (windowOpen)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_open, size: 14, color: Colors.green.shade700),
                    const SizedBox(width: 5),
                    Text(
                      'sessionWindowOpen'.tr,
                      style: TextStyle(
                        color: Colors.green.shade700,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              )
            else
              _banner(
                Colors.orange.shade800,
                Icons.lock_clock,
                controller.windowHint,
              ),
          ],
        ),
      ),
    );
  }

  Widget _setupCard(
    ColorScheme theme,
    SessionAttendance? att,
    bool closed,
    bool windowOpen,
    bool generating,
  ) {
    return Card(
      color: theme.onSecondary,
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'sessionQrDuration'.tr,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final minutes in controller.durations)
                  ChoiceChip(
                    label: Text('$minutes ${'minutesShort'.tr}'),
                    selected: controller.durationMinutes.value == minutes,
                    onSelected: (_) =>
                        controller.durationMinutes.value = minutes,
                    showCheckmark: false,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'sessionQrHint'.tr,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: theme.onSurface.withValues(alpha: 0.75),
              ),
            ),
            if (closed) ...[
              const SizedBox(height: 10),
              _banner(
                Colors.blueGrey.shade700,
                Icons.stop_circle_outlined,
                'sessionClosedBanner'.trArgs(['${att?.count ?? 0}']),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: ElevatedButton.icon(
                onPressed: (windowOpen && !generating)
                    ? controller.generateQr
                    : null,
                icon: generating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.qr_code_2),
                label: Text(
                  closed ? 'sessionReopenAttendance'.tr : 'sessionCreateQr'.tr,
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _countdown(String remaining) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.red.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          remaining,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.red.shade700,
          ),
        ),
      ),
    );
  }

  Widget _qrCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.shade300,
            blurRadius: 12,
            spreadRadius: 3,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: QrImageView(
        data: controller.generatedText.value,
        version: QrVersions.auto,
        size: 240,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.circle,
          color: Colors.blue,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.circle,
          color: Colors.black,
        ),
      ),
    );
  }

  Widget _infoCard(ColorScheme theme, SessionAttendance? att) {
    final expiry = att?.expiresAt ?? controller.currentQr?.expirationTime;
    final s = controller.session;
    return Card(
      color: const Color(0xFF2563EB),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoRow('module'.tr, s.tenMon),
            _infoRow('classLabel'.tr, s.maLop),
            _infoRow('sessionDateLabel'.tr, controller.dateLabel),
            _infoRow('sessionCodeLabel'.tr, s.id),
            if (expiry != null)
              _infoRow('sessionExpiresAt'.tr, _hhmm(expiry)),
          ],
        ),
      ),
    );
  }

  Widget _studentsCard(ColorScheme theme, SessionAttendance? att) {
    final entries = (att?.students.entries.toList() ?? [])
      ..sort((a, b) {
        final ta = a.value.markedAt;
        final tb = b.value.markedAt;
        if (ta == null && tb == null) return a.key.compareTo(b.key);
        if (ta == null) return 1;
        if (tb == null) return -1;
        return ta.compareTo(tb);
      });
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
                Icon(
                  Icons.how_to_reg,
                  size: 20,
                  color: Colors.green.shade700,
                ),
                const SizedBox(width: 8),
                Text(
                  'sessionAttendedCount'.trArgs(['${att?.count ?? 0}']),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
                  ),
                ),
                if (att?.closed == true) ...[
                  const Spacer(),
                  Text(
                    'sessionClosedTag'.tr,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              Text(
                'sessionNoStudentsYet'.tr,
                style: TextStyle(
                  fontSize: 12.5,
                  color: theme.onSurface.withValues(alpha: 0.6),
                ),
              )
            else
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: const Color(0xFF2563EB).withValues(alpha: 0.12),
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entries[i].value.name.isEmpty
                              ? entries[i].key
                              : entries[i].value.name,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                      Text(
                        _hhmm(entries[i].value.markedAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner(Color color, IconData icon, String text) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: color, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
