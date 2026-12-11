import 'package:viitor_cam/features/language_settings.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:viitor_cam/features/membership/apple_subscriptions.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';
import 'package:viitor_cam/features/membership/paywall_entry.dart';

const yearId = 'yearly';
const monthId = 'monthly';
const weekId = 'weekly';

const yearTitle = 'ViiTorCam 年度会员';
const monthTitle = 'ViiTorCam 月度会员';
const weekTitle = 'ViiTorCam 周度会员';

const yearNo = 'P-year';
const monthNo = 'P-month';
const weekNo = 'P-week';

/// 级别数字越小越高级，与 App Store Connect 一致：年 1、月 2、周 3。
class _Api extends Fake implements MembershipApi {
  _Api({this.active = true, this.productNo = monthNo, this.publishTiers = true});

  final bool active;
  final String? productNo;
  final bool publishTiers;

  int reads = 0;
  final callbacks = StreamController<Map<String, dynamic>>.broadcast();
  final verified = <String>[];

  Map<String, dynamic> _status() => {
    'active': active,
    'productNo': ?productNo,
    if (active) 'startAt': DateTime.now().millisecondsSinceEpoch - 86400000,
    if (active)
      'endAt': DateTime.now().millisecondsSinceEpoch + 30 * 86400000,
  };

  @override
  bool get unauthorized => false;
  @override
  Future<Map<String, dynamic>> status() async {
    reads++;
    return _status();
  }

  @override
  Stream<Map<String, dynamic>> membershipEvents() => callbacks.stream;
  @override
  Future<String> purchaseAccount() async => 'owner';
  @override
  Future<Map<String, String>> historicalPeriods(
    List<Map<String, Object>> periods,
  ) async => {};

  @override
  Future<List<Map<String, dynamic>>> plans() async => [
    {'productId': yearId, 'productNo': yearNo, if (publishTiers) 'tier': 1},
    {'productId': monthId, 'productNo': monthNo, if (publishTiers) 'tier': 2},
    {'productId': weekId, 'productNo': weekNo, if (publishTiers) 'tier': 3},
  ];

  @override
  Future<AppleConfirmation> verifyApple(
    String product,
    String transactionId, {
    required bool restore,
    String? accountToken,
  }) async {
    verified.add(product);
    return AppleConfirmation.accepted;
  }

  @override
  void close() {}
}

class _Store extends Fake implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();

  ProductDetails _product(String id, String title, String price) =>
      ProductDetails(
        id: id,
        title: title,
        description: '',
        price: price,
        rawPrice: 1,
        currencyCode: 'CNY',
      );

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  PurchaseParam? lastPurchase;
  final finished = <String?>[];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(
    productDetails: [
      if (identifiers.contains(yearId)) _product(yearId, yearTitle, '¥115'),
      if (identifiers.contains(monthId)) _product(monthId, monthTitle, '¥9.90'),
      if (identifiers.contains(weekId)) _product(weekId, weekTitle, '¥2.90'),
    ],
    notFoundIDs: [],
  );

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    lastPurchase = purchaseParam;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    finished.add(purchase.purchaseID);
  }
}

PurchaseDetails _purchase(String productId) => SK2PurchaseDetails(
  productID: productId,
  purchaseID: 'transaction-$productId',
  status: PurchaseStatus.purchased,
  appAccountToken: 'owner',
  transactionDate: DateTime.now().millisecondsSinceEpoch.toString(),
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'app_store',
  ),
);

Future<AppleSubscriptions> _open(WidgetTester tester, _Api api, _Store store) async {
  final sub = AppleSubscriptions('', membershipApi: api, purchaseStore: store);
  await tester.pumpWidget(
    AppleSubscriptionScope(
      notifier: sub,
      child: const MaterialApp(home: AppleSubscriptionPage()),
    ),
  );
  await tester.pumpAndSettle();
  return sub;
}

Future<void> _close(
  WidgetTester tester,
  AppleSubscriptions sub,
  _Api api,
  _Store store,
) async {
  await tester.pumpWidget(const SizedBox());
  sub.dispose();
  await api.callbacks.close();
  await store.updates.close();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('首次墙关闭只展示一次，独立操作在服务端核验成功后继续', (tester) async {
    final api = _Api(active: false, productNo: null);
    final store = _Store();
    final sub = AppleSubscriptions('', membershipApi: api, purchaseStore: store, loadUnfinished: () async => []);
    late BuildContext entry;
    await tester.pumpWidget(AppleSubscriptionScope(notifier: sub, child: MaterialApp(
      home: Builder(builder: (context) {
        entry = context;
        return const Scaffold(body: Text('原页面'));
      }),
    )));
    await tester.pumpAndSettle();
    final first = enterPaywall(entry, PaywallEntry.onboarding);
    expect(await enterPaywall(entry, PaywallEntry.pose), isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSubscriptionPage), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(await first, isFalse);
    expect(await enterPaywall(entry, PaywallEntry.onboarding), isFalse);
    for (final route in [
      (PaywallEntry.membership, AppleSubscriptionPage),
      (PaywallEntry.pose, PoseSubscriptionPage),
      (PaywallEntry.guide, PoseSubscriptionPage),
    ]) {
      final visit = enterPaywall(entry, route.$1);
      await tester.pumpAndSettle();
      expect(find.byType(route.$2), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(await visit, isFalse);
    }
    final next = enterPaywall(entry, PaywallEntry.filter);
    await tester.pumpAndSettle();
    expect(find.byType(FilterSubscriptionPage), findsOneWidget);
    api.callbacks.add({'active': true, 'productNo': yearNo});
    await tester.pumpAndSettle();
    expect(await next, isTrue);
    expect(find.text('原页面'), findsOneWidget);
    await _close(tester, sub, api, store);
  });

  testWidgets('已打开的订阅页同步五种语言，保留所选商品和商店价格', (tester) async {
    final api = _Api(active: false, productNo: null);
    final store = _Store();
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sub = await _open(tester, api, store);
    addTearDown(() => appLanguage.value = AppLanguage.simplified);
    await tester.ensureVisible(find.text(monthTitle));
    await tester.tap(find.text(monthTitle));
    sub.report('购买已取消。');
    for (final (language, title, restore, canceled) in [
      (AppLanguage.traditional, '會員權益與管理', '恢復購買', '購買已取消。'),
      (AppLanguage.english, 'Membership', 'Restore purchases', 'Purchase canceled.'),
      (AppLanguage.japanese, 'メンバーシップ管理', '購入を復元', '購入をキャンセルしました。'),
      (AppLanguage.korean, '멤버십 관리', '구매 복원', '구매를 취소했습니다.'),
      (AppLanguage.simplified, '会员权益与管理', '恢复购买', '购买已取消。'),
    ]) {
      appLanguage.value = language;
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text(restore), findsOneWidget);
      expect(sub.message, canceled);
      expect(find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == canceled), findsOneWidget);
      expect(find.text('¥9.90'), findsOneWidget);
    }
    await tester.tap(find.text('开启我的 PLUS 体验'));
    await tester.pump();
    expect(store.lastPurchase?.productDetails.id, monthId);
    await _close(tester, sub, api, store);
  });

  testWidgets('未开通会员时三档都能直接订阅', (tester) async {
    final store = _Store();
    final api = _Api(active: false, productNo: null);
    final sub = await _open(tester, api, store);

    expect(find.text('开通 ViiTorCam Plus'), findsOneWidget);
    for (final title in [yearTitle, monthTitle, weekTitle]) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.ensureVisible(find.text(monthTitle));
    await tester.tap(find.text(monthTitle));
    await tester.pump();
    expect(store.lastPurchase, isNull);
    await tester.tap(find.text('开启我的 PLUS 体验'));
    await tester.pump();
    expect(store.lastPurchase?.productDetails.id, monthId);

    await _close(tester, sub, api, store);
  });

  testWidgets('月会员保留当前套餐信息，只展示年付升级选项', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = await _open(tester, api, store);

    expect(find.bySemanticsLabel(RegExp('当前套餐：$monthTitle')), findsOneWidget);

    expect(find.text(yearTitle), findsOneWidget);
    expect(find.text('升级到$yearTitle'), findsOneWidget);
    expect(find.text(monthTitle), findsNothing);
    expect(find.text(weekTitle), findsNothing);

    await _close(tester, sub, api, store);
  });

  testWidgets('390 宽设计稿的年会员页面对齐会员卡和权益表', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    final store = _Store();
    final api = _Api(productNo: yearNo);
    final sub = await _open(tester, api, store);
    final hero = find.image(const AssetImage('assets/onboarding/paywall-wine.jpg'));
    expect(tester.getRect(hero), const Rect.fromLTWH(23, 112, 344, 156));
    expect(tester.getTopLeft(find.text('权益')), const Offset(38, 311));
    final table = find.ancestor(of: find.text('权益'), matching: find.byType(Stack)).first;
    expect(tester.getRect(table), const Rect.fromLTWH(23, 292, 344, 195));
    for (final benefit in ['姿势拍摄', '全部姿势引导', '全部滤镜使用', '全部内容拍摄保存']) {
      expect(find.descendant(of: table, matching: find.text(benefit)), findsOneWidget);
    }
    expect(find.text('会员权益与管理'), findsOneWidget);
    expect(find.text('恢复购买'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    await _close(tester, sub, api, store);
  });

  testWidgets('恢复已确认的订阅，等待两秒后提示恢复成功', (tester) async {
    final api = _Api();
    final store = _Store();
    final sub = AppleSubscriptions('', membershipApi: api, purchaseStore: store,
      loadEntitlements: () async => [SK2Transaction(id:'tx', originalId:'tx', productId:monthId,
          purchaseDate:'0',appAccountToken:'owner')]);
    await tester.pumpWidget(AppleSubscriptionScope(notifier:sub,
      child:const MaterialApp(home:AppleSubscriptionPage())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复购买'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:1999));
    final restoringLabel = find.text('恢复中');
    expect(restoringLabel, findsOneWidget);
    expect(DefaultTextStyle.of(tester.element(restoringLabel)).style.color,
        const Color(0xff710014));
    expect(tester.getRect(find.byType(AppBar)).contains(tester.getCenter(restoringLabel)), isTrue);
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    expect(find.text('恢复成功'), findsNothing);
    await tester.pump(const Duration(milliseconds:1));
    await tester.pumpAndSettle();
    expect(find.text('恢复成功'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('恢复购买'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('恢复成功'), findsNothing);
    expect(store.lastPurchase,isNull);
    await _close(tester,sub,api,store);
  });

  testWidgets('点击升级用年付商品发起 App Store 购买', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = await _open(tester, api, store);

    await tester.tap(
      find.text('升级到$yearTitle'),
    );
    await tester.pump();

    expect(store.lastPurchase?.productDetails.id, yearId);
    expect(store.lastPurchase?.applicationUserName, 'owner');

    await _close(tester, sub, api, store);
  });

  testWidgets('升级付款后先显示等待计费确认，服务端确认后切到年会员', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = await _open(tester, api, store);

    await tester.tap(
      find.text('升级到$yearTitle'),
    );
    await tester.pump();
    store.updates.add([_purchase(yearId)]);
    await tester.pump();

    expect(sub.message, contains('等待计费确认'));
    expect(api.verified, [yearNo]);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(find.bySemanticsLabel(RegExp('当前套餐：$monthTitle')), findsOneWidget);

    final now = DateTime.now().millisecondsSinceEpoch;
    api.callbacks.add({
      'active': true,
      'productNo': yearNo,
      'startAt': now - 1000,
      'endAt': now + 365 * 86400000,
    });
    await tester.pumpAndSettle();

    expect(sub.message, isEmpty);
    expect(find.bySemanticsLabel(RegExp('当前套餐：$yearTitle')), findsOneWidget);
    expect(store.finished, ['transaction-$yearId']);
    expect(find.byType(FilledButton), findsNothing);

    await _close(tester, sub, api, store);
  });

  testWidgets('后端没有下发级别时，会员看不到任何购买入口', (tester) async {
    final store = _Store();
    final api = _Api(publishTiers: false);
    final sub = await _open(tester, api, store);

    expect(find.bySemanticsLabel(RegExp('当前套餐：$monthTitle')), findsOneWidget);
    expect(find.text('订阅'), findsNothing);
    expect(find.text('升级'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);

    await _close(tester, sub, api, store);
  });
}
