import 'package:qr_attendly/services/QrApiClient.dart';

/// A refresh belongs to the visible workspace only. Panels register and
/// unregister as navigation changes. Swipes and the desktop button share it.
class WorkspaceRefresh {
  final Set<Future<void> Function()> _listeners = {};
  Future<void>? _running;

  void add(Future<void> Function() listener) => _listeners.add(listener);
  void remove(Future<void> Function() listener) => _listeners.remove(listener);

  Future<void> run() {
    final current = _running;
    if (current != null) return current;
    final pending = Future.wait([
      for (final listener in _listeners.toList())
        Future<void>.sync(listener).catchError((Object _) {}),
    ]).then<void>((_) {});
    _running = pending;
    return pending.whenComplete(() {
      if (identical(_running, pending)) _running = null;
    });
  }
}

/// Never retain visible stale records when authentication or membership fails.
bool workspaceAccessDenied(Object? error) => error is QrApiException &&
    (error.status == 401 || error.status == 403 ||
      const {'ACCOUNT_CHANGED','MEMBERSHIP_REQUIRED','UNAUTHENTICATED'}.contains(error.code));
