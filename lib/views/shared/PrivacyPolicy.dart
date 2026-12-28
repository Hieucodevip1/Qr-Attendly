import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/app_contact.dart';

class PrivacyPolicy extends StatelessWidget {
  const PrivacyPolicy({super.key});

  @override
  Widget build(BuildContext context) {
    final vietnamese = Get.locale?.languageCode == 'vi';
    const sections = [
      ['privacy1Title', 'privacy1Body'],
      ['privacy2Title', 'privacy2Body'],
      ['privacy3Title', 'privacy3Body'],
      ['privacy4Title', 'privacy4Body'],
      ['privacy5Title', 'privacy5Body'],
      ['privacy6Title', 'privacy6Body'],
      ['privacy7Title', 'privacy7Body'],
      ['privacy8Title', 'privacy8Body'],
      ['privacy9Title', 'privacy9Body'],
    ];

    return Scaffold(
      appBar: AppBar(title: Text('privacyPolicy'.tr)),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final section in sections) ...[
                Text(
                  section[0].tr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(section[1].tr, style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 16),
              ],
              Text(
                vietnamese ? 'Nhập lịch học và hỗ trợ học tập' : 'Schedule import and academic support',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                vietnamese
                    ? 'Khi sử dụng nhận dạng lịch học trên Android, nội dung PDF hoặc ảnh được xử lý trên thiết bị. Hãy kiểm tra lịch đã nhận dạng trước khi lưu. Các cảnh báo chuyên cần sử dụng kết quả điểm danh đã ghi nhận để hỗ trợ theo dõi; không tự động quyết định kỷ luật. Thông báo lớp học và trường chỉ dành cho đối tượng có quyền xem.'
                    : 'Android schedule recognition processes the PDF or image on the device. Review the recognized schedule before saving. Attendance alerts use recorded attendance to support monitoring; they do not automatically decide disciplinary actions. Class and school announcements are limited to authorized audiences.',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              Text(
                'privacyEmail'.trArgs([AppContact.email]),
                style: const TextStyle(
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(height: 30),
              Center(
                child: Text(
                  'copyright'.tr,
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
