/// A failed client acknowledgement does not necessarily mean the server write
/// failed. Resolve ambiguous outcomes using a fresh server read of the request.
enum ReviewDecisionResult {
  approved,
  rejected,
  alreadyProcessed,
  notSaved,
  unknown,
}

Future<ReviewDecisionResult> resolveReviewDecision({
  required bool approve,
  required Future<void> Function() commit,
  required Future<String?> Function() readServerStatus,
}) async {
  final desired = approve ? 'approved' : 'rejected';
  final confirmed = approve ? ReviewDecisionResult.approved : ReviewDecisionResult.rejected;
  try {
    await commit();
    return confirmed;
  } catch (_) {
    try {
      final status = await readServerStatus();
      if (status == desired) return confirmed;
      if (status == 'approved' || status == 'rejected') {
        return ReviewDecisionResult.alreadyProcessed;
      }
      if (status == 'pending') return ReviewDecisionResult.notSaved;
    } catch (_) {
      // Treat an unavailable server read as unknown, not a failed decision.
    }
    return ReviewDecisionResult.unknown;
  }
}

extension ReviewDecisionMessage on ReviewDecisionResult {
  String get messageKey => switch (this) {
    ReviewDecisionResult.approved => 'reviewDecisionApproved',
    ReviewDecisionResult.rejected => 'reviewDecisionRejected',
    ReviewDecisionResult.alreadyProcessed => 'reviewDecisionAlreadyProcessed',
    ReviewDecisionResult.notSaved => 'reviewDecisionNotSaved',
    ReviewDecisionResult.unknown => 'reviewDecisionUnknown',
  };
}
