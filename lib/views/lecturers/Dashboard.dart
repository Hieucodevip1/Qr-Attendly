import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Lecture/DashboardController.dart';
import 'package:qr_attendly/controllers/Shared/SemesterController.dart';
import 'package:qr_attendly/views/shared/OrgScopeBar.dart';

class LectureDashboard extends StatelessWidget {
  const LectureDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final LectureDashboardController controller =
        Get.isRegistered<LectureDashboardController>()
            ? Get.find<LectureDashboardController>()
            : Get.put(LectureDashboardController());
    double screenWidth = MediaQuery.of(context).size.width;
    int crossAxisCount = screenWidth > 600 ? 3 : 2; // Adjust for tablets
    final theme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.onSecondaryFixed,
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: Colors.white,
              child: Icon(Icons.person, size: 25),
            ),
            SizedBox(width: 8),
            Obx(() {
              return controller.isLoading.value
                  ? const CircularProgressIndicator(color: Colors.blue)
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('hello'.tr, style: const TextStyle(fontSize: 14)),
                      Text(
                        controller.lectureName.value,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  );
            }),
          ],
        ),
      ),
      body: Obx(() {
        // Read observables here (not inside LayoutBuilder) so Obx tracks them.
        final ready = controller.timetableReady.value;
        final count = controller.teachingCount.value;
        final isStaff = controller.isStaff;
        final scope = controller.scope.value;
        final semesterLabel =
            Get.find<SemesterController>().config.value.label;
        final items = <Map<String, dynamic>>[
          {
            'icon': 'assets/icons/generateqr.svg',
            'label': 'generateQr'.tr,
            'route': '/GenerateQr',
          },
          {
            'icon': 'assets/icons/schedule.svg',
            'label': 'schedule'.tr,
            'route': '/LectureSchedule',
            'subtitle': _scheduleSubtitle(ready: ready, count: count),
          },
          {
            'icon': 'assets/icons/studentlist.svg',
            'label': 'studentList'.tr,
            'route': '/StudentList',
          },
          {
            'icon': 'assets/icons/announce.svg',
            'label': 'announcement'.tr,
            'route': '/Announcement',
          },
          if (scope?.isPlatformAdmin == true)
            {
              'iconData': Icons.account_balance_outlined,
              'label': 'schoolCatalog'.tr,
              'route': '/SchoolCatalog',
            },
          if (isStaff)
            {
              'iconData': Icons.admin_panel_settings_outlined,
              'label': 'timetableAdmin'.tr,
              'route': '/TimetableAdmin',
              'subtitle': scope?.roleLabelKey.tr,
            },
        ];
        return SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.all(screenWidth * 0.05), // Responsive padding
          child: Column(
            children: [
              if (scope != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: OrgScopeBar(
                    schoolId: scope.schoolId,
                    facultyId: scope.facultyId,
                    facultyName: scope.facultyName,
                    roleKey: scope.roleLabelKey,
                    leadingText: 'yourOrganisation'.tr,
                  ),
                ),
              // Responsive Grid Layout
              LayoutBuilder(
                builder: (context, constraints) {
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 20,
                      childAspectRatio: 1.2,
                    ),
                    itemBuilder: (context, index) {
                      return _dashboardItem(
                        context: context,
                        iconPath: items[index]['icon'] as String?,
                        iconData: items[index]['iconData'] as IconData?,
                        label: items[index]['label']!,
                        subtitle: items[index]['subtitle'] as String?,
                        onTap: () => Get.toNamed(items[index]['route']),
                      );
                    },
                  );
                },
              ),
              SizedBox(height: MediaQuery.of(context).size.height * 0.05),
              // "View Attendance" Card
              Card(
                elevation: 3,
                color: theme.onSecondary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ListTile(
                  leading: SvgPicture.asset(
                    'assets/icons/attendance-person.svg',
                    width: 30,
                    height: 30,
                    color: theme.onPrimary,
                  ),
                  title: Text(
                    'viewAttendance'.tr,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  trailing: Icon(Icons.arrow_forward_ios, size: 18),
                  onTap: () => Get.toNamed('/LectureAttendance'),
                ),
              ),
              const SizedBox(height: 12),
              if (isStaff) ...[
                Card(
                  elevation: 3,
                  color: theme.onSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.admin_panel_settings_outlined,
                      color: theme.onPrimary,
                      size: 28,
                    ),
                    title: Text(
                      'timetableAdmin'.tr,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '${scope?.roleLabelKey.tr ?? ''} · ${'currentSemester'.tr}: $semesterLabel',
                    ),
                    trailing: Icon(Icons.arrow_forward_ios, size: 18),
                    onTap: () => Get.toNamed('/TimetableAdmin'),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  elevation: 3,
                  color: theme.onSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.upload_file,
                      color: theme.onPrimary,
                      size: 28,
                    ),
                    title: Text(
                      'importSchedule'.tr,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text('${'currentSemester'.tr}: $semesterLabel'),
                    trailing: Icon(Icons.arrow_forward_ios, size: 18),
                    onTap: () => Get.toNamed('/ImportSchedule'),
                  ),
                ),
              ] else ...[
                Card(
                  elevation: 1,
                  color: theme.onSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.info_outline,
                      color: theme.onPrimary,
                      size: 26,
                    ),
                    title: Text(
                      'timetableManagedByStaff'.tr,
                      style: TextStyle(fontSize: 13.5, height: 1.35),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
      }),
    );
  }

  String? _scheduleSubtitle({required bool ready, required int count}) {
    if (!ready) return null;
    if (count == 0) return 'timetableNotAvailable'.tr;
    return 'timetableSessionsCount'.trArgs(['$count']);
  }

  Widget _dashboardItem({
    required BuildContext context,
    String? iconPath,
    IconData? iconData,
    required String label,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: Card(
        color: theme.secondary, // Match StudentDashboard's theme
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconData != null)
                Icon(iconData, size: 50, color: Colors.white)
              else if (iconPath != null)
                SvgPicture.asset(
                  iconPath,
                  width: 50,
                  height: 50,
                  colorFilter: ColorFilter.mode(
                    Colors.white,
                    BlendMode.srcIn,
                  ),
                ),
              SizedBox(height: 10),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
