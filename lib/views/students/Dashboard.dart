import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/DashboardController.dart'; // For navigation
import 'package:qr_attendly/views/shared/OrgScopeBar.dart';

class StudentDashboard extends StatelessWidget {
  const StudentDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final StudentDashboardController controller =
        Get.isRegistered<StudentDashboardController>()
            ? Get.find<StudentDashboardController>()
            : Get.put(StudentDashboardController());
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
                  ? const CircularProgressIndicator()
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('hello'.tr, style: const TextStyle(fontSize: 14)),
                      Text(
                        controller.studentName.value,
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
        final count = controller.timetableCount.value;
        final cls = controller.studentMaLop.value;
        final hasLhps = controller.studentMaLHPs.isNotEmpty;
        final scope = controller.scope.value;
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
                    itemCount: 4,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 20,
                      childAspectRatio: 1.2,
                    ),
                    itemBuilder: (context, index) {
                      List<Map<String, dynamic>> items = [
                        {
                          'icon': 'assets/icons/scan qr.svg',
                          'label': 'scanQr'.tr,
                          'route': '/Scanqr',
                        },
                        {
                          'icon': 'assets/icons/schedule.svg',
                          'label': 'schedule'.tr,
                          'route': '/StudentSchedule',
                          'subtitle': _scheduleSubtitle(
                            ready: ready,
                            count: count,
                            cls: cls,
                            hasLhps: hasLhps,
                          ),
                        },
                        {
                          'icon': 'assets/icons/modules3.svg',
                          'label': 'modules'.tr,
                          'route': '/Modules',
                        },
                        {
                          'icon': 'assets/icons/sign-history.svg',
                          'label': 'signHistory'.tr,
                          'route': '/SignHistory',
                        },
                      ];

                      return _dashboardItem(
                        iconPath: items[index]['icon']!,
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
                  onTap: () => Get.toNamed('/StudentAttendance'),
                ),
              ),
            ],
          ),
        ),
      );
      }),
    );
  }

  String? _scheduleSubtitle({
    required bool ready,
    required int count,
    required String cls,
    required bool hasLhps,
  }) {
    if (!ready) return null;
    if (count == 0) return 'timetableNotAvailable'.tr;
    if (cls.isNotEmpty && !hasLhps) {
      return 'timetableSessionsCountWithClass'.trArgs([cls, '$count']);
    }
    return 'timetableSessionsCount'.trArgs(['$count']);
  }

  Widget _dashboardItem({
    required String iconPath,
    required String label,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Builder(
      builder: (context) {
        final theme = Theme.of(context).colorScheme;
        return GestureDetector(
          onTap: onTap,
          child: Card(
            color:
                theme.secondary, // Changed from Colors.blue to theme.secondary
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.asset(
                    iconPath,
                    width: 50,
                    height: 50,
                    colorFilter: const ColorFilter.mode(
                      Colors.white,
                      BlendMode.srcIn,
                    ),
                  ),
                  SizedBox(height: 10),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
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
      },
    );
  }
}
