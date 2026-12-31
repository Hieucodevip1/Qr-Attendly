import 'package:qr_attendly/models/SchoolMembership.dart';

enum WorkspaceEntryMode { personal, school, resume }

/// Navigation preference only, never a source of authorization.
class WorkspaceEntryIntent {
  final WorkspaceEntryMode mode;
  final String? schoolId;
  const WorkspaceEntryIntent.personal()
      : mode = WorkspaceEntryMode.personal, schoolId = null;
  const WorkspaceEntryIntent.school(this.schoolId)
      : mode = WorkspaceEntryMode.school;
  const WorkspaceEntryIntent.resume()
      : mode = WorkspaceEntryMode.resume, schoolId = null;
}

/// Decide which already-issued grant to reverify. Independent classes and
/// administrative permissions remain explicitly selected from the workspace.
class WorkspaceEntryPolicy {
  static const personalPreference = 'personal';

  static String preferenceKey(String uid) => 'workspace.last.v1.$uid';

  static SchoolMembership? preferred({
    required WorkspaceEntryIntent intent,
    required bool emailVerified,
    required List<SchoolMembership> memberships,
    String? lastMembershipId,
  }) {
    if (!emailVerified || intent.mode == WorkspaceEntryMode.personal) return null;
    if (intent.mode == WorkspaceEntryMode.resume &&
        lastMembershipId == personalPreference) return null;
    if (intent.mode == WorkspaceEntryMode.school &&
        (intent.schoolId == null || intent.schoolId!.isEmpty)) return null;
    final eligible = memberships.where((grant) =>
        !grant.independent &&
        (intent.mode != WorkspaceEntryMode.school || grant.schoolId == intent.schoolId))
        .toList();
    if (eligible.length == 1) return eligible.single;
    final remembered = eligible.where((grant) => grant.id == lastMembershipId).toList();
    return remembered.length == 1 ? remembered.single : null;
  }

  /// Personal sign-in enters the home of a single unambiguous membership:
  /// the remembered last choice, else the only official grant, else the only
  /// independent class. Multiple choices stay on the workspace page.
  static SchoolMembership? personalHome({
    required bool emailVerified,
    required List<SchoolMembership> memberships,
    String? lastMembershipId,
  }) {
    if (!emailVerified) return null;
    if (lastMembershipId != null && lastMembershipId != personalPreference) {
      final remembered = memberships.where((m) => m.id == lastMembershipId).toList();
      if (remembered.length == 1) return remembered.single;
    }
    final official = memberships.where((m) => !m.independent).toList();
    if (official.length == 1) return official.single;
    if (official.isNotEmpty) return null;
    final independent = memberships.where((m) => m.independent).toList();
    return independent.length == 1 ? independent.single : null;
  }
}
