import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:viitor_cam/features/welcome_notice.dart';

void main() {
  testWidgets('首次启动显示可滚动的说明，确认后下次启动直接进入', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('viitorcam/settings');
    var requests = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'requestInitialCameraPermission');
      requests++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = MaterialApp(
      home: WelcomeNoticeGate(onReady: () async {}, child: const Text('应用首页')),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用 ViiTor Cam'), findsOneWidget);
    expect(find.text('应用首页'), findsNothing);
    final scroll = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.maxScrollExtent, greaterThan(0));
    final button = find.text('我知道了');
    final center = tester.getCenter(button);
    await tester.drag(scroll, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(tester.getCenter(button), center);
    expect(requests, 0);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('应用首页'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('应用首页'), findsOneWidget);
  });
}
