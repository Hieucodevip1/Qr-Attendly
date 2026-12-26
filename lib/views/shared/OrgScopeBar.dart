import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/services/OrgService.dart';

/// Compact context bar showing which school, faculty and role the current
/// screen belongs to. Used on sign-in, sign-up and dashboards so the user
/// always sees the organisation context instead of guessing it.
class OrgScopeBar extends StatefulWidget {
  final String schoolId;
  final String facultyId;
  final String facultyName;
  final String? roleKey;
  final String? leadingText;

  const OrgScopeBar({
    super.key,
    required this.schoolId,
    this.facultyId = '',
    this.facultyName = '',
    this.roleKey,
    this.leadingText,
  });

  @override
  State<OrgScopeBar> createState() => _OrgScopeBarState();
}

class _OrgScopeBarState extends State<OrgScopeBar> {
  String _schoolName = '';
  String _facultyName = '';

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(OrgScopeBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schoolId != widget.schoolId ||
        oldWidget.facultyId != widget.facultyId ||
        oldWidget.facultyName != widget.facultyName) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final school = await OrgService.schoolNameOf(widget.schoolId);
    var faculty = widget.facultyName.trim();
    if (faculty.isEmpty && widget.facultyId.trim().isNotEmpty) {
      faculty = await OrgService.facultyNameOfId(widget.facultyId);
    }
    if (faculty.isEmpty && widget.facultyId.trim().isNotEmpty) {
      faculty = widget.facultyId;
    }
    if (!mounted) return;
    setState(() {
      _schoolName = school;
      _facultyName = faculty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final schoolLabel = _schoolName.isNotEmpty
        ? _schoolName
        : (widget.schoolId.isEmpty ? UserScope.defaultSchoolId : widget.schoolId);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF2563EB).withValues(alpha: 0.25),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.leadingText != null && widget.leadingText!.isNotEmpty)
            Text(
              widget.leadingText!,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF1E40AF),
                fontWeight: FontWeight.w500,
              ),
            ),
          _chip(Icons.account_balance_rounded, schoolLabel),
          if (_facultyName.isNotEmpty)
            _chip(Icons.school_outlined, _facultyName),
          if (widget.roleKey != null)
            _chip(Icons.badge_outlined, widget.roleKey!.tr),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF2563EB)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF1E3A8A),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
