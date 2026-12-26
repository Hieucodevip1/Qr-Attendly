import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Mode chips (my / by class / by room) and the class or room selector.
class ScheduleFilterBar extends StatelessWidget {
  final String viewMode;
  final bool hasPersonal;
  final String personalLabel;
  final List<String> classes;
  final List<String> rooms;
  final String selectedMaLop;
  final String selectedRoom;
  final ValueChanged<String> onModeChanged;
  final ValueChanged<String> onMaLopChanged;
  final ValueChanged<String> onRoomChanged;

  const ScheduleFilterBar({
    super.key,
    required this.viewMode,
    required this.hasPersonal,
    required this.personalLabel,
    required this.classes,
    required this.rooms,
    required this.selectedMaLop,
    required this.selectedRoom,
    required this.onModeChanged,
    required this.onMaLopChanged,
    required this.onRoomChanged,
  });

  Widget _chip(String mode, String label, IconData icon) {
    final selected = viewMode == mode;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 18,
        color: selected ? Colors.white : Colors.blue[700],
      ),
      label: Text(label),
      selected: selected,
      onSelected: (value) {
        if (value) onModeChanged(mode);
      },
      selectedColor: Colors.blue,
      backgroundColor: Colors.blue.withValues(alpha: 0.08),
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.blue[700],
        fontWeight: FontWeight.w500,
      ),
      showCheckmark: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (hasPersonal)
              _chip('my', personalLabel, Icons.person_outline),
            _chip('class', 'byClass'.tr, Icons.groups_outlined),
            _chip('room', 'byRoom'.tr, Icons.meeting_room_outlined),
          ],
        ),
        const SizedBox(height: 12),
        if (viewMode == 'class')
          DropdownButtonFormField<String>(
            key: ValueKey('class-$selectedMaLop-${classes.length}'),
            initialValue: classes.contains(selectedMaLop) ? selectedMaLop : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'selectClass'.tr,
              prefixIcon: const Icon(Icons.groups_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            items: classes
                .map(
                  (item) => DropdownMenuItem(
                    value: item,
                    child: Text(item, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) onMaLopChanged(value);
            },
          ),
        if (viewMode == 'room')
          DropdownButtonFormField<String>(
            key: ValueKey('room-$selectedRoom-${rooms.length}'),
            initialValue: rooms.contains(selectedRoom) ? selectedRoom : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'selectRoom'.tr,
              prefixIcon: const Icon(Icons.meeting_room_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            items: rooms
                .map(
                  (item) => DropdownMenuItem(
                    value: item,
                    child: Text(item, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) onRoomChanged(value);
            },
          ),
      ],
    );
  }
}
