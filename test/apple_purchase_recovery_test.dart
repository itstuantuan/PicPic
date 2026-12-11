import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:viitor_cam/features/membership/apple_subscriptions.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

class _Api extends Fake implements MembershipApi {
  _Api({this.confirmation = AppleConfirmation.pending});

  AppleConfirmation confirmation;
  final history = <String, String>{};
  final callbacks = StreamController<Map<String, dynamic>>.broadcast();

  @override
  bool get unauthorized => false;
  @override
  Future<Map<String, dynamic>> status() async => {'active': false};
  @override
  Stream<Map<String, dynamic>> membershipEvents() => callbacks.stream;
  @override
  Future<String> purchaseAccount() async => 'owner';
  @override
  Future<Map<String, String>> historicalPeriods(
    List<Map<String, Object>> periods,
  ) async => history;
  @override
  Future<List<Map<String, dynamic>>> plans() async => [
    {'productId': 'monthly', 'productNo': 'P-month', 'tier': 2},
  ];
  @override
  Future<AppleConfirmation> verifyApple(
    String product,
    String transactionId, {
    required bool restore,
    String? accountToken,
  }) async => confirmation;
  @override
  void close() {}
}

class _Store extends Fake implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final product = ProductDetails(
    id: 'monthly',
    title: 'monthly',
    description: '',
    price: '1',
    rawPrice: 1,
    currencyCode: 'CNY',
  );

  final finished = <String?>[];

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(productDetails: [product], notFoundIDs: []);
  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async =>
      true;
  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    finished.add(purchase.purchaseID);
  }
}

PurchaseDetails _purchase(String owner) => SK2PurchaseDetails(
  productID: 'monthly',
  purchaseID: 'tx-1',
  status: PurchaseStatus.purchased,
  appAccountToken: owner,
  transactionDate: DateTime.now().millisecondsSinceEpoch.toString(),
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'app_store',
  ),
);

Future<void> _close(AppleSubscriptions sub, _Api api, _Store store) async {
  sub.dispose();
  await api.callbacks.close();
  await store.updates.close();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('超过两分钟没有支付结果时解除锁定，可以重新购买', (tester) async {
    final store = _Store();
    final api = _Api();
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
    );
    await tester.pumpAndSettle();

    await sub.start(store.product);
    expect(sub.purchasing, isTrue);
    expect(sub.canBuy('monthly'), isFalse);

    await tester.pump(const Duration(seconds: 121));

    expect(sub.purchasing, isFalse);
    expect(sub.purchaseProduct, isNull);
    expect(sub.canBuy('monthly'), isTrue);
    expect(sub.message, contains('未收到'));

    await _close(sub, api, store);
  });

  testWidgets('迟到的支付结果仍会被处理，不受超时影响', (tester) async {
    final store = _Store();
    final api = _Api(confirmation: AppleConfirmation.accepted);
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
    );
    await tester.pumpAndSettle();

    await sub.start(store.product);
    await tester.pump(const Duration(seconds: 121));
    expect(sub.purchasing, isFalse);

    store.updates.add([_purchase('owner')]);
    await tester.pumpAndSettle();

    expect(api.history, isEmpty);
    expect(sub.message, isNot(contains('未收到')));

    await _close(sub, api, store);
  });

  testWidgets('属于其他账号的交易会被结束，不再反复重投', (tester) async {
    final store = _Store();
    final api = _Api(confirmation: AppleConfirmation.otherAccount);
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
    );
    await tester.pumpAndSettle();

    await sub.start(store.product);
    store.updates.add([_purchase('owner')]);
    await tester.pumpAndSettle();

    expect(store.finished, ['tx-1']);
    expect(sub.message, contains('其他账号'));

    await _close(sub, api, store);
  });

  for (final paid in [false, true]) {
    testWidgets(paid ? '过期但已付款待确认的交易保留凭据' : '过期且连续三次查不到凭据的旧交易会被结束', (
      tester,
    ) async {
      if (paid)
        SharedPreferences.setMockInitialValues({
          'apple.paid.owner.stale': <String>['monthly', 'waiting'],
        });
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final store = _Store();
      final api = _Api();
      final now = DateTime.now().millisecondsSinceEpoch;
      final snapshot = <SK2Transaction>[
        SK2Transaction(
          productId: 'monthly',
          id: 'stale',
          originalId: 'stale',
          purchaseDate: (now - 600000).toString(),
          expirationDate: (now - 300000).toString(),
          appAccountToken: 'owner',
        ),
      ];
      final sub = AppleSubscriptions(
        '',
        membershipApi: api,
        purchaseStore: store,
        loadUnfinished: () async => snapshot,
      );
      await tester.pumpAndSettle();

      expect(sub.pending.keys, contains('stale'));
      expect(store.finished, isEmpty);
      expect(sub.message, contains(paid ? '等待计费确认' : '尚未核实'));

      await sub.refresh(checkUnfinished: true);
      await tester.pumpAndSettle();
      expect(store.finished, isEmpty);

      await sub.refresh(checkUnfinished: true);
      await tester.pumpAndSettle();
      if (paid) {
        expect(store.finished, isEmpty);
        expect(sub.pending.keys, contains('stale'));
        expect(sub.canBuy('yearly'), isFalse);
        expect(sub.message, contains('stale'));
      } else {
        expect(store.finished, ['stale']);
        expect(sub.pending, isEmpty);
        expect(sub.message, contains('已结束'));
      }

      debugDefaultTargetPlatformOverride = null;
      await _close(sub, api, store);
    });
  }
}
