import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/onboarding.dart';
import 'package:viitor_cam/features/pages.dart';

void main() {
  testWidgets('个人中心按设计尺寸展示已保存的拍照方案', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 46, bottom: 34);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({
      profileKey: jsonEncode({
        'scene': '旅行',
        'styles': ['自然清新', '松弛随性'],
        'focus': ['姿势', '手部动作'],
      }),
    });
    await tester.pumpWidget(const MaterialApp(home: SavedPhotoPlanPage()));
    await tester.pumpAndSettle();
    expect(find.text('自然随性的旅行写真'), findsOneWidget);
    final card = tester.getRect(find.byType(PhotoPlanCard));
    expect(card.topLeft, const Offset(23, 112));
    expect(card.width, 344);
    expect(card.height, closeTo(436, 1));
    expect(
      tester.getRect(find.byType(FilledButton)),
      const Rect.fromLTWH(23, 738, 344, 52),
    );
    for (final name in ['imgSit', 'imgStand']) {
      final image = find.image(AssetImage('assets/onboarding/$name.png'));
      expect(tester.getRect(image).top, closeTo(333, 1));
      expect(tester.getSize(image).width, 145);
    }
  });
}
