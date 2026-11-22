import 'package:auto_finance/features/notification/presentation/widgets/notification_access_intro.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('auto_finance/notification');
  const title = 'Catat transaksi otomatis?';
  late int launches;
  late int checks;
  bool? access = false;

  Widget screen() => MaterialApp(
    home: Scaffold(
      body: NotificationAccessIntro(
        openSettings: () async {
          launches++;
        },
        child: const Text('Transaksi'),
      ),
    ),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    launches = 0;
    checks = 0;
    access = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'isNotificationListenerEnabled');
          checks++;
          return access;
        });
  });

  testWidgets('decline leaves Home available and stays dismissed on reopen', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('Tidak sekarang'));
    await tester.pumpAndSettle();

    expect(find.text('Transaksi'), findsOneWidget);
    expect(launches, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(checks, 1);
  });

  testWidgets('allow opens Android settings once without assuming a grant', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Izinkan'));
    await tester.pumpAndSettle();
    expect(launches, 1);
    expect(access, false);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(launches, 1);
  });

  testWidgets('existing permission skips the explanation', (tester) async {
    access = true;
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(launches, 0);
    expect(checks, 1);
  });

  testWidgets('an unsupported platform still opens Home', (tester) async {
    access = null;
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(find.text('Transaksi'), findsOneWidget);
  });
}
