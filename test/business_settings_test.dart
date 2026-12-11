import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/notebook.dart';
import 'package:viitor_cam/features/pages.dart';

class _Notebook extends Notebook {
  bool cleared = false;
  @override
  Future<NotebookData> build() async =>
      const NotebookData('昵称', {}, [], [], [], []);
  @override
  Future<void> clearAccountData() async {
    cleared = true;
  }
}

void main() {
  test('账号信息统一隐藏手机号中间四位并省略中国区号', () {
    for (final phone in [
      '13812345678',
      '+8613812345678',
      '+86 138 1234 5678',
      '86-13812345678',
    ]) {
      expect(maskedProfilePhone(phone), '138  • • • •  5678');
    }
    expect(maskedProfilePhone(null), isEmpty);
  });

  testWidgets('个人中心隐藏账号入口并保留方案及协议', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var logouts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          logoutProvider.overrideWithValue(() {
            logouts++;
          }),
          notebookProvider.overrideWith(_Notebook.new),
        ],
        child: const MaterialApp(home: ProfilePage()),
      ),
    );
    final upgrade = find.bySemanticsLabel('升级会员');
    expect(upgrade, findsOneWidget);
    expect(
      find.image(const AssetImage('assets/onboarding/profile-membership.png')),
      findsOneWidget,
    );
    await tester.tap(upgrade);
    await tester.pumpAndSettle();
    expect(find.text('会员订阅'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final plan = tester.getRect(find.widgetWithText(InkWell, '我的拍照方案'));
    expect(plan.top, 6 + 156 + 20);
    expect(plan.size, const Size(344, 64));
    for (final label in ['账号信息', '退出登录', '注销账号', '用户 ID']) {
      expect(find.textContaining(label), findsNothing);
    }
    expect(find.text('语言设置'), findsNothing);
    expect(find.text('帮助与反馈'), findsNothing);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('用户协议'), findsOneWidget);
    expect(logouts, 0);
  });
}
