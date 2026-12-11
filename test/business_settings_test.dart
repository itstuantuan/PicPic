import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:viitor_cam/features/language_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/business_api.dart';
import 'package:viitor_cam/features/membership/apple_subscriptions.dart';
import 'package:viitor_cam/features/notebook.dart';
import 'package:viitor_cam/features/pages.dart';

class _SubscriptionStatus extends ChangeNotifier implements AppleSubscriptions {
  @override
  bool? membershipActive;

  @override
  Future<bool?> verifyPaywallEntry() async => membershipActive;
  @override
  bool get closed => false;
  @override
  bool get transactionPending => false;
  @override
  String? get activeProduct => membershipActive == true ? 'monthly' : null;

  void activate() {
    membershipActive = true;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  testWidgets('语言页显示五种语言，日语选择保存并同步个人中心', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(() => appLanguage.value = AppLanguage.simplified);
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: ProfilePage())));
    await tester.tap(find.text('语言设置'));
    await tester.pumpAndSettle();
    for (final language in AppLanguage.values) {
      expect(find.text(language.label), findsOneWidget);
    }
    await tester.tap(find.text('日本語'));
    await tester.pumpAndSettle();
    expect(find.text('言語設定'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('日本語'), findsOneWidget);
    expect(find.text('マイ撮影プラン'), findsOneWidget);
    appLanguage.value = AppLanguage.simplified;
    await loadAppLanguage();
    expect(appLanguage.value, AppLanguage.japanese);
  });

  testWidgets('会员开通后展示有效会员卡并可进入订阅页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final status = _SubscriptionStatus();
    addTearDown(status.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: AppleSubscriptionScope(
        notifier: status,
        child: const ProfilePage(),
      )),
    ));
    expect(find.bySemanticsLabel('升级会员'), findsOneWidget);
    status.activate();
    await tester.pump();
    final card = find.bySemanticsLabel('ViiTorCam Plus，会员有效');
    expect(tester.getRect(card), const Rect.fromLTWH(23, 6, 344, 76));
    expect(find.text('会员有效'), findsOneWidget);
    expect(find.bySemanticsLabel('升级会员'), findsNothing);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(AppleSubscriptionPage), findsOneWidget);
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
    expect(find.text('升级会员'), findsOneWidget);
    expect(tester.getSize(upgrade), const Size(344, 76));
    await tester.tap(upgrade);
    await tester.pumpAndSettle();
    expect(find.text('订阅尚未开放'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final plan = tester.getRect(find.widgetWithText(InkWell, '我的拍照方案'));
    expect(plan.top, 6 + 76 + 20);
    expect(plan.size, const Size(344, 64));
    final account = tester.getRect(find.widgetWithText(InkWell, '账号信息'));
    expect(account.top - plan.top, 280);
    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('语言设置'), findsOneWidget);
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
