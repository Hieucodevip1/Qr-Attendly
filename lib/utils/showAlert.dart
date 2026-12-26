import 'dart:async';
import 'package:flutter/material.dart';

/// A stable application messenger survives route changes and avoids the
/// GetX snackbar overlay race when a loading dialog closes on Flutter Web.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showAlert(String title, String message, Color color) {
  void deliver(int attempt) {
    final messenger = appMessengerKey.currentState;
    if (messenger == null || !messenger.mounted) {
      if (attempt < 3) Timer(const Duration(milliseconds: 120), () => deliver(attempt + 1));
      return;
    }
    try {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(message, style: const TextStyle(color: Colors.white)),
          ],
        ),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
    } catch (error) {
      if (attempt < 3) {
        Timer(const Duration(milliseconds: 120), () => deliver(attempt + 1));
      } else {
        debugPrint('Alert unavailable: $error');
      }
    }
  }
  // Let Navigator finish removing the loading dialog / replacing the route.
  WidgetsBinding.instance.addPostFrameCallback((_) => deliver(0));
  WidgetsBinding.instance.ensureVisualUpdate();
}
