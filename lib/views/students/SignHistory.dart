import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/controllers/Student/SignHistory.dart';
import 'package:qr_attendly/models/SignHistory.dart';

class SignHistory extends StatelessWidget {
  final SignHistoryController controller = Get.find();

  SignHistory({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'signHistory'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: theme.onSecondaryFixed,
      ),
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Obx(() {
          if (controller.isLoading.value) {
            return Center(child: CircularProgressIndicator(color: Colors.blue));
          }
          if (controller.signHistoryList.isEmpty) {
            return Center(
              child: Text(
                'noSignHistory'.tr,
                style: const TextStyle(fontSize: 18, color: Colors.grey),
              ),
            );
          }

          // Displaying sign-in history as simple ListTiles
          return ListView.builder(
            itemCount: controller.signHistoryList.length,
            itemBuilder: (context, index) {
              SignHistoryModel sign = controller.signHistoryList[index];
              return ListTile(
                leading: const Icon(Icons.check_circle, color: Colors.green),
                title: Text(
                  sign.moduleCode,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'timeSignedPrefix'.trArgs([sign.timeSigned]),
                ),
                trailing: Text(
                  sign.status == 'Signed' ? 'statusSigned'.tr : sign.status,
                  style: const TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 10,
                ),
              );
            },
          );
        }),
      ),
    );
  }
}
