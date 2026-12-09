import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/onboarding.dart';

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(440, 956),
    const Size(412, 960),
  ]) {
    testWidgets('$size 引导铺满屏幕并可完成方案保存', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var finished = false;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: Onboarding(onFinished: () => finished = true)),
      );
      expect(
        tester.getRect(
          find.image(const AssetImage('assets/onboarding/imgCover.png')),
        ),
        Offset.zero & size,
      );
      expect(
        tester.getRect(find.byTooltip('下一步')).bottom,
        lessThan(size.height - 34),
      );
      Future<void> next() async {
        await tester.tap(find.byTooltip('下一步'));
        await tester.pumpAndSettle();
      }

      await next();
      await next();
      await next();
      expect(find.text('请至少选择一项'), findsOneWidget);
      await tester.tap(find.text('双手不知道放哪里'));
      await next();
      await tester.tap(find.text('日常 · 记录生活'));
      await next();
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      await next();
      await next();
      await tester.tap(find.byTooltip('按下快门'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('重新演示'), findsOneWidget);
      await next();
      expect(find.text('你的专属日常\n拍照方案准备好了'), findsOneWidget);
      await tester.tap(find.byTooltip('保存方案并登录'));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      final profile = jsonDecode(
        (await onboardingStorage.read(key: profileKey))!,
      );
      expect(profile['scene'], '日常');
      expect(profile['focus'], ['双手不知道放哪里']);
    });
  }
}
