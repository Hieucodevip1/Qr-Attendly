import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/Notification.dart';
import 'package:qr_attendly/services/NotificationRepository.dart';

/// Side effects are separate from selection/deletion logic so unit tests
/// need neither a snackbar overlay nor the device clipboard.
abstract class NotificationEffects {
  void deleted(int count, VoidCallback undo);
  void restored();
  Future<void> copy(String text);
}

class GetNotificationEffects implements NotificationEffects {
  @override
  void deleted(int count, VoidCallback undo) {
    Get.snackbar(
      'msgDeleted'.tr,
      'msgNotificationsDeleted'.trArgs(['$count']),
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      mainButton: TextButton(
        onPressed: () { Get.closeCurrentSnackbar(); undo(); },
        child: Text('msgUndo'.tr, style: const TextStyle(color: Colors.white)),
      ),
      duration: const Duration(seconds: 5),
    );
  }

  @override
  void restored() {
    Get.snackbar('msgUndo'.tr, 'msgNotificationsRestored'.tr,
      snackPosition: SnackPosition.BOTTOM, backgroundColor: Colors.green,
      duration: const Duration(seconds: 2));
  }

  @override
  Future<void> copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    Get.snackbar('msgCopied'.tr, 'msgNotificationsCopied'.tr,
      snackPosition: SnackPosition.BOTTOM, backgroundColor: Colors.blue);
  }
}

class NotificationController extends GetxController {
  NotificationController({
    NotificationRepository? repository,
    NotificationEffects? effects,
  }) : _repository = repository ?? FirebaseNotificationRepository(),
       _effects = effects ?? GetNotificationEffects();

  final NotificationRepository _repository;
  final NotificationEffects _effects;
  final notifications = <NotificationModel>[].obs;
  final selectedIndexes = <int>{}.obs;
  final deletedItems = <NotificationModel>[].obs;
  final deletedIndexes = <int>[].obs;

  StreamSubscription<List<NotificationModel>>? _subscription;
  Set<String> deletedHashes = {};
  final isLoading = false.obs;

  @override
  void onInit() {
    super.onInit();
    isLoading.value = true;
    try {
      deletedHashes = _repository.loadDeletedHashes();
      _subscription = _repository.watch().listen((items) {
        _updateAndSort(items);
        isLoading.value = false;
      }, onError: (Object error) {
        debugPrint('Notification feed unavailable: $error');
        isLoading.value = false;
      });
      unawaited(_repository.requestPermissions().catchError((Object error) {
        debugPrint('Notification permissions unavailable: $error');
      }));
    } catch (error) {
      debugPrint('Notification setup unavailable: $error');
      isLoading.value = false;
    }
  }

  void _saveDeletedHashes() {
    unawaited(_repository.saveDeletedHashes(Set<String>.of(deletedHashes))
        .catchError((Object error) {
      debugPrint('Could not save notification preferences: $error');
    }));
  }

  String _generateHash(NotificationModel n) =>
      '${n.from}_${n.title}_${n.content}_${n.timestamp.toIso8601String()}';

  void _updateAndSort(List<NotificationModel> items) {
    final selected = _validIndexes.map((i) => _generateHash(notifications[i])).toSet();
    final filtered = items.where((n) => !deletedHashes.contains(_generateHash(n))).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    notifications.assignAll(filtered);
    selectedIndexes.clear();
    selectedIndexes.addAll([
      for (var i = 0; i < filtered.length; i++)
        if (selected.contains(_generateHash(filtered[i]))) i,
    ]);
  }

  List<int> get _validIndexes => selectedIndexes
      .where((i) => i >= 0 && i < notifications.length).toList()..sort();

  void toggleSelection(int index) {
    if (index < 0 || index >= notifications.length) return;
    if (!selectedIndexes.remove(index)) selectedIndexes.add(index);
  }

  void clearSelection() => selectedIndexes.clear();

  void deleteSelectedNotifications() {
    final indexes = _validIndexes;
    clearSelection();
    if (indexes.isEmpty) return;
    deletedItems.assignAll(indexes.map((i) => notifications[i]));
    deletedIndexes.assignAll(indexes);
    deletedHashes.addAll(deletedItems.map(_generateHash));
    _saveDeletedHashes();
    // Remove from highest to lowest index so adjacent selections stay correct.
    for (final index in indexes.reversed) {
      notifications.removeAt(index);
    }
    _effects.deleted(deletedItems.length, undoDelete);
  }

  void undoDelete() {
    if (deletedItems.isEmpty) return;
    deletedHashes.removeAll(deletedItems.map(_generateHash));
    _saveDeletedHashes();
    final existing = notifications.map(_generateHash).toSet();
    notifications.addAll(deletedItems.where((n) => !existing.contains(_generateHash(n))));
    sortByTime();
    deletedItems.clear();
    deletedIndexes.clear();
    _effects.restored();
  }

  Future<void> copySelectedNotifications() async {
    final indexes = _validIndexes;
    if (indexes.isEmpty) {
      clearSelection();
      return;
    }
    final text = indexes.map((i) {
      final n = notifications[i];
      final fromLabel = n.from == 'Admin' ? 'fromAdmin'.tr
          : n.from == 'Lecturer' ? 'fromLecturer'.tr : n.from;
      return 'msgNotificationCopyFormat'.trArgs([
        fromLabel, n.title, n.content, '${n.timestamp}'
      ]);
    }).join('\n-----------------\n');
    clearSelection();
    await _effects.copy(text);
  }

  void sortByTime() {
    clearSelection();
    notifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  @override
  void onClose() {
    _subscription?.cancel();
    super.onClose();
  }
}
