import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/business_api.dart';
import 'package:viitor_cam/features/notebook.dart';
import 'package:viitor_cam/features/pages.dart';

class _AccountApi implements BusinessApi {
  int requests = 0;
  @override
  Future<void> deleteAccount() async {
    requests++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
    for (final phone in ['13812345678', '+8613812345678', '+86 138 1234 5678', '86-13812345678']) {
      expect(maskedProfilePhone(phone), '138  • • • •  5678');
    }
    expect(maskedProfilePhone(null), isEmpty);
  });

  testWidgets('个人中心退出弹窗按设计尺寸展示并等待确认', (tester) async {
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
    final account = tester.getRect(find.widgetWithText(InkWell, '账号信息'));
    expect(account.top - plan.top, 208);
    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('语言设置'), findsNothing);
    expect(find.text('帮助与反馈'), findsNothing);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('用户协议'), findsOneWidget);
    final entry = find.text('退出登录');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('确定要退出当前账号吗？'), findsOneWidget);
    final surface = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    expect(tester.getRect(surface), const Rect.fromLTWH(23, 320, 344, 164));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(logouts, 0);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(logouts, 1);
  });
  testWidgets('注销账号只结束会话并保留账号数据', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _AccountApi();
    final book = _Notebook();
    var logouts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          businessProvider.overrideWithValue(api),
          logoutProvider.overrideWithValue(() {
            logouts++;
          }),
          notebookProvider.overrideWith(() => book),
        ],
        child: const MaterialApp(home: ProfilePage()),
      ),
    );
    await tester.ensureVisible(find.text('注销账号'));
    await tester.tap(find.text('注销账号'));
    await tester.pumpAndSettle();
    expect(find.text('是否注销账号？'), findsOneWidget);
    expect(logouts, 0);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(logouts, 1);
    expect(api.requests, 0);
    expect(book.cleared, false);
  });
}
