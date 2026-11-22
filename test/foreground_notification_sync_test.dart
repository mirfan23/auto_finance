import 'dart:async';

import 'package:auto_finance/features/notification/application/services/foreground_notification_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('checks on resume and once at each pending deadline', (
    tester,
  ) async {
    final pending = StreamController<List<DateTime>>();
    var calls = 0;
    final coordinator = ForegroundNotificationSync(
      pendingTimes: pending.stream,
      now: tester.binding.clock.now,
      sync: () async {
        calls++;
      },
    );
    addTearDown(() async {
      coordinator.dispose();
      await pending.close();
    });
    final now = tester.binding.clock.now();
    pending.add([now, now.add(const Duration(seconds: 20))]);
    coordinator.setForeground(true);
    await tester.pump();
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 59));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 2);
    await tester.pump(const Duration(seconds: 20));
    expect(calls, 3);
    await tester.pump(const Duration(minutes: 5));
    expect(calls, 3);
  });

  testWidgets('pausing cancels deadlines and resume picks up overdue work', (
    tester,
  ) async {
    final pending = StreamController<List<DateTime>>();
    var calls = 0;
    final coordinator = ForegroundNotificationSync(
      pendingTimes: pending.stream,
      now: tester.binding.clock.now,
      sync: () async {
        calls++;
      },
    );
    addTearDown(() async {
      coordinator.dispose();
      await pending.close();
    });
    pending.add([tester.binding.clock.now()]);
    coordinator.setForeground(true);
    await tester.pump();
    coordinator.setForeground(false);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
    coordinator.setForeground(true);
    await tester.pump();
    expect(calls, 2);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 2);
  });

  testWidgets('a deadline during a sync queues a single follow-up', (
    tester,
  ) async {
    final pending = StreamController<List<DateTime>>();
    final firstSync = Completer<void>();
    var calls = 0;
    final coordinator = ForegroundNotificationSync(
      pendingTimes: pending.stream,
      now: tester.binding.clock.now,
      sync: () async {
        calls++;
        if (calls == 1) await firstSync.future;
      },
    );
    addTearDown(() async {
      coordinator.dispose();
      await pending.close();
    });
    pending.add([tester.binding.clock.now()]);
    coordinator.setForeground(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 60));
    expect(calls, 1);
    firstSync.complete();
    await tester.pump();
    expect(calls, 2);
  });
}
