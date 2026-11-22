import 'dart:async';
import 'dart:developer' as developer;

import 'package:auto_finance/features/transaction/domain/usecases/finalize_pending_usecase.dart';

/// Schedules local work only while the app is active.
class ForegroundNotificationSync {
  ForegroundNotificationSync({
    required Stream<List<DateTime>> pendingTimes,
    required Future<void> Function() sync,
    DateTime Function() now = DateTime.now,
  }) : _sync = sync,
       _now = now {
    _pending = pendingTimes.listen(
      (times) {
        _deadlines = times
            .map((time) => time.add(FinalizePendingUseCase.timeout))
            .toList();
        _schedule();
      },
      onError: (Object error, StackTrace stack) {
        developer.log(
          'Could not read pending deadlines',
          error: error,
          stackTrace: stack,
        );
      },
    );
  }

  final Future<void> Function() _sync;
  final DateTime Function() _now;
  late final StreamSubscription<List<DateTime>> _pending;
  List<DateTime> _deadlines = const [];
  Timer? _timer;
  DateTime? _scheduledFor;
  bool _foreground = false;
  bool _running = false;
  bool _runAgain = false;

  void setForeground(bool active) {
    if (_foreground == active) return;
    _foreground = active;
    if (active) {
      unawaited(_run());
    } else {
      _timer?.cancel();
      _timer = null;
      _scheduledFor = null;
      _runAgain = false;
    }
  }

  void _schedule() {
    if (!_foreground) return;
    final now = _now();
    DateTime? next;
    for (final deadline in _deadlines) {
      if (deadline.isAfter(now) && (next == null || deadline.isBefore(next))) {
        next = deadline;
      }
    }
    // Keep the existing timer if its item still exists and its callback is
    // already due. A stream update should not cancel that final attempt.
    if (_scheduledFor == next ||
        (_scheduledFor != null &&
            !_scheduledFor!.isAfter(now) &&
            _deadlines.contains(_scheduledFor))) {
      return;
    }
    _timer?.cancel();
    _scheduledFor = next;
    _timer = next == null
        ? null
        : Timer(next.difference(now), () {
            _scheduledFor = null;
            _timer = null;
            unawaited(_run());
          });
  }

  Future<void> _run() async {
    if (!_foreground) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    _running = true;
    try {
      do {
        _runAgain = false;
        try {
          await _sync();
        } catch (error, stack) {
          developer.log(
            'Foreground notification sync failed',
            error: error,
            stackTrace: stack,
          );
        }
      } while (_foreground && _runAgain);
    } finally {
      _running = false;
      _schedule();
    }
  }

  void dispose() {
    setForeground(false);
    unawaited(_pending.cancel());
  }
}
