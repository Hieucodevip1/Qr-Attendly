import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/controllers/Shared/NotificationController%20.dart';
import 'package:qr_attendly/models/Notification.dart';
import 'package:qr_attendly/services/NotificationRepository.dart';

class MemoryNotifications implements NotificationRepository {
  final items = [
    for (var i = 0; i < 4; i++)
      NotificationModel(
        from: ['Admin', 'System', 'Lecturer', 'Admin'][i],
        title: 'Message $i',
        content: 'Content $i',
        timestamp: DateTime.utc(2026, 12, 26, 12 - i),
      ),
  ];
  Set<String> hashes = {};

  @override
  Set<String> loadDeletedHashes() => Set.of(hashes);
  @override
  Future<void> saveDeletedHashes(Set<String> next) async { hashes = Set.of(next); }
  @override
  Future<void> requestPermissions() async {}
  @override
  Stream<List<NotificationModel>> watch() => Stream.value(items);
}

class MemoryEffects implements NotificationEffects {
  String? copied;
  int deletedCount = 0;
  int restoredCount = 0;
  @override
  void deleted(int count, VoidCallback undo) { deletedCount = count; }
  @override
  void restored() { restoredCount++; }
  @override
  Future<void> copy(String text) async { copied = text; }
}

void main() {
  late NotificationController controller;
  late MemoryNotifications repository;
  late MemoryEffects effects;

  setUp(() async {
    repository = MemoryNotifications();
    effects = MemoryEffects();
    controller = NotificationController(repository: repository, effects: effects);
    controller.onInit();
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() => controller.onClose());

  test('fixture feed has four notifications sorted by time', () {
    expect(controller.notifications.length, 4);
    expect(controller.notifications.first.from, 'Admin');
  });

  test('toggle selection adds/removes indexes', () {
    controller.toggleSelection(0);
    expect(controller.selectedIndexes, {0});
    controller.toggleSelection(0);
    expect(controller.selectedIndexes, isEmpty);
  });

  test('clear selection removes all indexes', () {
    controller.toggleSelection(0);
    controller.toggleSelection(1);
    controller.clearSelection();
    expect(controller.selectedIndexes, isEmpty);
  });

  test('delete adjacent items and undo preserve all items and their order', () {
    controller.toggleSelection(0);
    controller.toggleSelection(1);
    controller.deleteSelectedNotifications();
    expect(controller.notifications.map((n) => n.title), ['Message 2', 'Message 3']);
    expect(repository.hashes.length, 2);
    expect(effects.deletedCount, 2);
    controller.undoDelete();
    expect(controller.notifications.map((n) => n.title),
        ['Message 0', 'Message 1', 'Message 2', 'Message 3']);
    expect(repository.hashes, isEmpty);
    expect(effects.restoredCount, 1);
  });

  test('delete all and undo restores all', () {
    for (var i = 0; i < 4; i++) { controller.toggleSelection(i); }
    controller.deleteSelectedNotifications();
    expect(controller.notifications, isEmpty);
    controller.undoDelete();
    expect(controller.notifications.length, 4);
  });

  test('copy selected clears selection without calling device clipboard', () async {
    controller.toggleSelection(0);
    controller.toggleSelection(1);
    // Extra invalid index models a list that changed during selection.
    controller.selectedIndexes.add(100);
    await controller.copySelectedNotifications();
    expect(effects.copied, isNotEmpty);
    expect(controller.selectedIndexes, isEmpty);
  });

  test('undo with no deletion leaves list unchanged', () {
    final before = List<NotificationModel>.of(controller.notifications);
    controller.undoDelete();
    expect(controller.notifications, before);
  });

  test('invalid deletion indices are ignored', () {
    controller.selectedIndexes.addAll([0, 100]);
    controller.deleteSelectedNotifications();
    expect(controller.notifications.length, 3);
    expect(controller.selectedIndexes, isEmpty);
    controller.undoDelete();
    expect(controller.notifications.length, 4);
  });
}
