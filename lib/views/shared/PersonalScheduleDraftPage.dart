import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/models/PersonalScheduleDraft.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:uuid/uuid.dart';

/// Deliberately does not access Firestore or the attendance API. An authenticated
/// but unverified user can plan privately; no draft can be published or scanned.
class PersonalScheduleDraftPage extends StatefulWidget {
  final String uid;
  const PersonalScheduleDraftPage({super.key, required this.uid});

  @override
  State<PersonalScheduleDraftPage> createState() => _PersonalScheduleDraftPageState();
}

class _PersonalScheduleDraftPageState extends State<PersonalScheduleDraftPage> {
  late final StreamSubscription<User?> _subscription;
  List<PersonalScheduleDraft> _drafts = [];
  bool _busy = false;

  bool get _authorized => FirebaseAuth.instance.currentUser?.uid == widget.uid;
  String get _key => PersonalScheduleDraft.storageKey(widget.uid);

  @override
  void initState() {
    super.initState();
    if (_authorized) {
      final raw = GetStorage().read(_key);
      if (raw is List) {
        _drafts = raw.whereType<Map>().map(PersonalScheduleDraft.tryFromMap)
            .whereType<PersonalScheduleDraft>().toList();
        _sort(_drafts);
      }
    }
    _subscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (mounted && user?.uid != widget.uid) setState(() => _drafts = []);
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  static void _sort(List<PersonalScheduleDraft> drafts) => drafts.sort((a, b) {
    final date = a.date.compareTo(b.date);
    return date == 0 ? a.startMinute.compareTo(b.startMinute) : date;
  });

  Future<void> _save(List<PersonalScheduleDraft> next) async {
    if (!_authorized || _busy) return;
    setState(() => _busy = true);
    try {
      _sort(next);
      await GetStorage().write(_key, next.map((draft) => draft.toMap()).toList());
      if (mounted && _authorized) setState(() => _drafts = next);
    } catch (_) {
      if (mounted && _authorized) {
        showAlert('errorTitle'.tr, 'workspaceActionFailed'.tr, Colors.red);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([PersonalScheduleDraft? existing]) async {
    if (!_authorized || _busy) return;
    final result = await showDialog<PersonalScheduleDraft>(
      context: context, builder: (_) => _DraftEditor(existing: existing),
    );
    if (!mounted || !_authorized || result == null) return;
    await _save([..._drafts.where((item) => item.id != result.id), result]);
  }

  Future<void> _delete(PersonalScheduleDraft draft) async {
    if (!_authorized || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('personalDraftDelete'.tr),
        content: Text(draft.title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('cancel'.tr)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('personalDraftDelete'.tr)),
        ],
      ),
    );
    if (!mounted || !_authorized || confirmed != true) return;
    await _save(_drafts.where((item) => item.id != draft.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('personalDraftTitle'.tr)),
      body: !_authorized ? Center(child: Text('workspaceSignInFirst'.tr)) :
        ListView(padding: const EdgeInsets.all(16), children: [
          Text('personalDraftHint'.tr),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('add-personal-draft'),
            onPressed: _busy ? null : () => _edit(),
            icon: const Icon(Icons.add), label: Text('personalDraftAdd'.tr),
          ),
          if (_drafts.isEmpty) Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('personalDraftEmpty'.tr),
          ),
          for (final draft in _drafts) ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_note_outlined),
            title: Text(draft.title),
            subtitle: Text([
              localizations.formatMediumDate(draft.date),
              '${_time(draft.startMinute).format(context)} – ${_time(draft.endMinute).format(context)}',
              if (draft.room.isNotEmpty) draft.room,
              if (_drafts.any(draft.overlaps)) 'personalDraftOverlap'.tr,
            ].join('\n')),
            onTap: _busy ? null : () => _edit(draft),
            trailing: IconButton(
              tooltip: 'personalDraftDelete'.tr, icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : () => _delete(draft),
            ),
          ),
        ]),
    );
  }
}

TimeOfDay _time(int minute) => TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
int _minute(TimeOfDay time) => time.hour * 60 + time.minute;

class _DraftEditor extends StatefulWidget {
  final PersonalScheduleDraft? existing;
  const _DraftEditor({this.existing});
  @override
  State<_DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<_DraftEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _room = TextEditingController(text: widget.existing?.room ?? '');
  late DateTime _date = widget.existing?.date ?? DateUtils.dateOnly(DateTime.now());
  late TimeOfDay _start = _time(widget.existing?.startMinute ?? 7 * 60);
  late TimeOfDay _end = _time(widget.existing?.endMinute ?? 8 * 60 + 40);

  @override
  void dispose() {
    _title.dispose();
    _room.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context, initialDate: _date,
      firstDate: DateTime(_date.year - 5), lastDate: DateTime(_date.year + 5, 12, 31),
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  Future<void> _pickTime(bool start) async {
    final time = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (mounted && time != null) setState(() {
      if (start) { _start = time; } else { _end = time; }
    });
  }

  @override
  Widget build(BuildContext context) {
    final validTimes = PersonalScheduleDraft.validTimes(_minute(_start), _minute(_end));
    return AlertDialog(
      title: Text((widget.existing == null ? 'personalDraftAdd' : 'personalDraftEdit').tr),
      scrollable: true,
      content: Form(key: _form, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(
          controller: _title, maxLength: 120,
          decoration: InputDecoration(labelText: 'personalDraftSubject'.tr),
          validator: (value) => (value ?? '').trim().isEmpty ? 'required'.tr : null,
        ),
        TextFormField(controller: _room, maxLength: 80,
          decoration: InputDecoration(labelText: 'personalDraftRoom'.tr)),
        TextButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today_outlined),
          label: Text(MaterialLocalizations.of(context).formatMediumDate(_date))),
        TextButton.icon(onPressed: () => _pickTime(true), icon: const Icon(Icons.access_time),
          label: Text('${'personalDraftStart'.tr}: ${_start.format(context)}')),
        TextButton.icon(onPressed: () => _pickTime(false), icon: const Icon(Icons.access_time),
          label: Text('${'personalDraftEnd'.tr}: ${_end.format(context)}')),
        if (!validTimes) Text('personalDraftInvalidTime'.tr,
          style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('cancel'.tr)),
        FilledButton(onPressed: !validTimes ? null : () {
          if (_form.currentState?.validate() != true) return;
          Navigator.pop(context, PersonalScheduleDraft(
            id: widget.existing?.id ?? const Uuid().v4(), title: _title.text.trim(),
            room: _room.text.trim(), date: _date,
            startMinute: _minute(_start), endMinute: _minute(_end),
          ));
        }, child: Text('personalDraftSave'.tr)),
      ],
    );
  }
}
