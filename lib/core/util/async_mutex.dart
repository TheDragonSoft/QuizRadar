import 'dart:async';

/// Cooperative FIFO async mutex with a monotonic [mutationEpoch] counter.
///
/// Shared between `SyncNotifier` and destructive domain operations
/// (`deleteCourseCascade`, `mergeCourses`, `deleteSemesterCascade`,
/// `switchActiveSemester`) so an in-flight sync cannot write stale or orphan
/// rows after a concurrent deletion or semester switch.
class AsyncMutex {
  Future<void> _tail = Future<void>.value();
  int _mutationEpoch = 0;

  /// Increments whenever a destructive or scope-changing mutation runs.
  int get mutationEpoch => _mutationEpoch;

  /// Bumps [mutationEpoch] to signal in-flight work that persisted scope changed.
  void bumpMutationEpoch() {
    _mutationEpoch++;
  }

  /// Runs [action] exclusively in FIFO order.
  ///
  /// When [bumpsEpoch] is true, increments [mutationEpoch] upon entering the
  /// critical section.
  Future<T> runExclusive<T>(
    Future<T> Function() action, {
    bool bumpsEpoch = false,
  }) {
    final prev = _tail;
    final gate = Completer<void>();
    _tail = prev.then((_) => gate.future);

    return prev.then((_) async {
      try {
        if (bumpsEpoch) _mutationEpoch++;
        return await action();
      } finally {
        if (!gate.isCompleted) {
          gate.complete();
        }
      }
    });
  }
}
