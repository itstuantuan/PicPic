import 'dart:async';

import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:viitor_cam/features/membership/apple_subscriptions.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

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

  testWidgets('未开通会员时三档都能直接订阅', (tester) async {
    final store = _Store();
    final api = _Api(active: false, productNo: null);
    final sub = await _open(tester, api, store);

    expect(find.text('当前未开通会员'), findsOneWidget);
    for (final title in [yearTitle, monthTitle, weekTitle]) {
      final tile = find.widgetWithText(ListTile, title);
      expect(
        find.descendant(of: tile, matching: find.text('订阅')),
        findsOneWidget,
        reason: title,
      );
    }
    expect(find.text('升级'), findsNothing);

    await _close(tester, sub, api, store);
  });

  testWidgets('月会员只看到年付的升级入口，月付标记为当前套餐，周付不可点', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = await _open(tester, api, store);

    expect(find.textContaining('当前套餐：$monthTitle'), findsOneWidget);

    final yearTile = find.widgetWithText(ListTile, yearTitle);
    expect(
      find.descendant(of: yearTile, matching: find.text('升级')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: yearTile, matching: find.textContaining('立即生效')),
      findsOneWidget,
    );

    final monthTile = find.widgetWithText(ListTile, monthTitle);
    expect(
      find.descendant(of: monthTile, matching: find.text('当前套餐')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: monthTile, matching: find.text('订阅')),
      findsNothing,
    );

    final weekTile = find.widgetWithText(ListTile, weekTitle);
    expect(find.descendant(of: weekTile, matching: find.text('升级')), findsNothing);
    expect(find.descendant(of: weekTile, matching: find.text('订阅')), findsNothing);
    expect(find.text('订阅'), findsNothing);

    await _close(tester, sub, api, store);
  });

  testWidgets('点击升级用年付商品发起 App Store 购买', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = await _open(tester, api, store);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, yearTitle),
        matching: find.text('升级'),
      ),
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
      find.descendant(
        of: find.widgetWithText(ListTile, yearTitle),
        matching: find.text('升级'),
      ),
    );
    await tester.pump();
    store.updates.add([_purchase(yearId)]);
    await tester.pump();

    expect(sub.message, contains('等待计费确认'));
    expect(api.verified, [yearNo]);
    expect(find.textContaining('当前套餐：$monthTitle'), findsOneWidget);

    final now = DateTime.now().millisecondsSinceEpoch;
    api.callbacks.add({
      'active': true,
      'productNo': yearNo,
      'startAt': now - 1000,
      'endAt': now + 365 * 86400000,
    });
    await tester.pumpAndSettle();

    expect(sub.message, isEmpty);
    expect(find.textContaining('当前套餐：$yearTitle'), findsOneWidget);
    expect(store.finished, ['transaction-$yearId']);

    await _close(tester, sub, api, store);
  });

  testWidgets('后端没有下发级别时，会员看不到任何购买入口', (tester) async {
    final store = _Store();
    final api = _Api(publishTiers: false);
    final sub = await _open(tester, api, store);

    expect(find.textContaining('当前套餐：$monthTitle'), findsOneWidget);
    expect(find.text('订阅'), findsNothing);
    expect(find.text('升级'), findsNothing);
    expect(find.textContaining('管理订阅'), findsOneWidget);

    await _close(tester, sub, api, store);
  });
}
