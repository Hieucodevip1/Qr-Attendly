import 'dart:async';

import 'package:get/get.dart';
import 'package:flutter/material.dart';

void showAlert(String title, String message, Color color) {
  // After closing a loading dialog, the navigator overlay can be null for a
  // frame. Defer the snackbar slightly so Get.snackbar always finds an overlay.
  Timer(const Duration(milliseconds: 100), () {
    try {
      if (Get.overlayContext == null) return;
      Get.snackbar(
        title,
        message,
        snackPosition: SnackPosition.TOP,
        backgroundColor: color,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
        isDismissible: true,
        snackStyle: SnackStyle.FLOATING,
      );
    } catch (error) {
      debugPrint('showAlert failed: $error');
    }
  });
}
