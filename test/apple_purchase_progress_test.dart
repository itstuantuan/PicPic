import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:viitor_cam/features/membership/apple_subscriptions.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

class _Api extends Fake implements MembershipApi {
  _Api(this.token);
  @override
  bool get unauthorized => false;
  final String token;
  final queries = <bool>[];
  int reads = 0;
  final batches = <List<Map<String, Object>>>[];
  final history = <String, String>{};
  @override
  Future<Map<String, String>> historicalPeriods(
    List<Map<String, Object>> periods,
  ) async {
    batches.add(periods);
    return history;
  }

  @override
  Future<Map<String, dynamic>> status() async {
    reads++;
    return {'active': true};
  }

  final callbacks = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> membershipEvents() => callbacks.stream;
  @override
  Future<String> purchaseAccount() async => token;
  @override
  Future<List<Map<String, dynamic>>> plans() async => [
    {'productId': 'monthly', 'productNo': 'p'},
  ];
  @override
  Future<AppleConfirmation> verifyApple(
    String product,
    String transactionId, {
    required bool restore,
    String? accountToken,
  }) async {
    queries.add(restore);

    if (accountToken != token) throw StateError('wrong account');
    return AppleConfirmation.accepted;
  }

  @override
  void close() {}
}

class _Store extends Fake implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;
  final product = ProductDetails(
    id: 'monthly',
    title: 'monthly',
    description: '',
    price: '1',
    rawPrice: 1,
    currencyCode: 'CNY',
  );
  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}

  PurchaseParam? lastPurchase;
  bool duplicate = false;
  final finished = <String?>[];
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(productDetails: [product], notFoundIDs: []);
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    if (duplicate) {
      throw PlatformException(code: 'storekit_duplicate_product_object');
    }
    lastPurchase = purchaseParam;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    finished.add(purchase.purchaseID);
  }
}

PurchaseDetails _purchase(String? owner, {String json = ''}) =>
    SK2PurchaseDetails(
      productID: 'monthly',
      purchaseID: 'transaction',
      status: PurchaseStatus.purchased,
      appAccountToken: owner,
      transactionDate: DateTime.now().millisecondsSinceEpoch.toString(),
      verificationData: PurchaseVerificationData(
        localVerificationData: json,
        serverVerificationData: '',
        source: 'app_store',
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'expired renewals finish only individually confirmed periods without creating orders',
    (tester) async {
      final store = _Store();
      final api = _Api('owner')
        ..history.addAll({
          'old': 'delivered',
          'failed': 'failed',
          'foreign': 'delivered',
        });
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final now = DateTime.now().millisecondsSinceEpoch;
      SK2Transaction old(String id, String owner, int offset) => SK2Transaction(
        productId: 'monthly',
        id: id,
        originalId: id,
        purchaseDate: (now - 600000 + offset).toString(),
        expirationDate: (now - 300000 + offset).toString(),
        appAccountToken: owner,
      );
      final snapshot = [
        old('old', 'owner', 0),
        old('failed', 'owner', 2000),
        old('unknown', 'owner', 4000),
        old('foreign', 'other', 6000),
      ];
      final sub = AppleSubscriptions(
        '',
        membershipApi: api,
        purchaseStore: store,
        loadUnfinished: () async => snapshot,
      );
      await tester.pump();
      final replay = sub.pending['unknown']!;
      for (var i = 0; i < 5; i++) {
        store.updates.add([replay]);
      }
      await tester.pump();
      expect(api.batches.single.map((r) => r['transactionId']), [
        'old',
        'failed',
        'unknown',
      ]);
      expect(store.finished, ['old']);
      expect(sub.pending.keys, containsAll(['failed', 'unknown']));
      expect(sub.message, contains('联系客服'));
      expect(sub.membershipActive, isNot(true));
      expect(api.queries, isEmpty);
      snapshot.clear();
      await sub.refresh(checkUnfinished: true);
      expect(sub.pending, isEmpty);
      expect(api.batches, hasLength(1));
      expect(store.finished, ['old']);
      expect(sub.message, contains('failed'));
      debugDefaultTargetPlatformOverride = null;
      sub.dispose();
      await api.callbacks.close();
      await store.updates.close();
    },
  );
  testWidgets(
    'duplicate with an unfinished transaction keeps an explanation on screen',
    (tester) async {
      final store = _Store()..duplicate = true;
      final api = _Api('owner');
      final sub = AppleSubscriptions(
        '',
        membershipApi: api,
        purchaseStore: store,
      );
      await tester.pump();
      store.updates.add([_purchase('owner')]);
      await tester.pump();
      expect(sub.pending, isNotEmpty);
      await sub.start(store.product);
      expect(sub.message, contains('本次未发起新购买'));
      expect(api.queries, isEmpty);
      expect(store.finished, isEmpty);
      sub.dispose();
      await api.callbacks.close();
      await store.updates.close();
    },
  );
  testWidgets('opening the subscription page reads membership once per visit', (
    tester,
  ) async {
    final store = _Store();
    final api = _Api('owner');
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
    );
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      AppleSubscriptionScope(
        notifier: sub,
        child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
      ),
    );
    for (var visit = 1; visit <= 2; visit++) {
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const AppleSubscriptionPage()),
      );
      await tester.pumpAndSettle();
      expect(api.reads, visit);
      expect(find.text('会员有效'), findsOneWidget);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
    }
    expect(api.queries, isEmpty);
    await tester.pumpWidget(const SizedBox());
    sub.dispose();
    await api.callbacks.close();
    await store.updates.close();
  });
  testWidgets(
    'paid failure survives reopening, isolates accounts and releases on exact Apple revocation',
    (tester) async {
      final store = _Store();
      final api = _Api('owner');
      AppleSubscriptions open(_Api a) =>
          AppleSubscriptions('', membershipApi: a, purchaseStore: store);
      var sub = open(api);
      await tester.pump();
      await sub.start(store.product);
      store.updates.add([_purchase('owner')]);
      await tester.pump();
      api.callbacks.add({'active': false, 'lastStatus': 6});
      await tester.pump();
      expect(sub.message, contains('会员开通失败'));
      expect(sub.message, contains('联系客服'));
      expect(api.queries, [false]);
      expect(sub.message, contains('transaction'));
      expect(sub.canBuy('monthly'), isFalse);
      store.lastPurchase = null;
      await sub.start(store.product);
      expect(store.lastPurchase, isNull);
      expect(store.finished, isEmpty);
      sub.dispose();
      final b = _Api('other');
      sub = open(b);
      await tester.pump();
      expect(sub.message, isNot(contains('transaction')));
      expect(sub.canBuy('monthly'), isTrue);
      sub.dispose();
      sub = open(api);
      await tester.pump();
      expect(sub.message, contains('请勿重复付款'));
      expect(sub.canBuy('monthly'), isFalse);
      api.callbacks.add({'active': false, 'lastStatus': 5});
      await tester.pump();
      expect(sub.canBuy('monthly'), isFalse);
      store.updates.add([
        _purchase(
          'owner',
          json: '{"transactionId":"transaction","productId":"monthly","revocationDate":1000}',
        ),
      ]);
      await tester.pump();
      expect(sub.canBuy('monthly'), isTrue);
      expect(store.finished, ['transaction']);
      expect(api.queries, [false]);
      sub.dispose();
      await api.callbacks.close();
      await b.callbacks.close();
      await store.updates.close();
    },
  );
  testWidgets('a replay without a purchase intent makes no billing request', (
    tester,
  ) async {
    final store = _Store();
    final api = _Api('owner');
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
    );
    await tester.pump();
    store.updates.add([_purchase('owner'), _purchase('owner')]);
    await tester.pump();
    expect(api.queries, isEmpty);
    expect(sub.canBuy('monthly'), isTrue);
    sub.dispose();
    await api.callbacks.close();
    await store.updates.close();
  });
  testWidgets(
    'submit once and wait for a pushed callback, including after a long delay',
    (tester) async {
      final store = _Store();
      final api = _Api('owner');
      final sub = AppleSubscriptions(
        '',
        membershipApi: api,
        purchaseStore: store,
      );
      await tester.pump();
      await sub.start(store.product);
      store.updates.add([_purchase('owner'), _purchase('owner')]);
      await tester.pump();
      await tester.pump(const Duration(days: 1));
      expect(api.queries, [false]);
      expect(store.finished, isEmpty);
      expect(sub.message, contains('等待计费'));
      api.callbacks.add({
        'active': true,
        'productNo': 'p',
        'startAt': 0,
        'endAt': DateTime.now().millisecondsSinceEpoch + 60000,
      });
      await tester.pump();
      expect(sub.membershipActive, isTrue);
      expect(store.finished, ['transaction']);
      expect(sub.message, isEmpty);
      sub.dispose();
      await api.callbacks.close();
      await store.updates.close();
    },
  );
  testWidgets('主动恢复时仅在所有可恢复订阅都属于其他账号时提示', (tester) async {
    final entitlements = <SK2Transaction>[];
    final store = _Store();
    final api = _Api('owner');
    final sub = AppleSubscriptions(
      '',
      membershipApi: api,
      purchaseStore: store,
      loadEntitlements: () async => entitlements,
    );
    await tester.pump();
    for (final owner in ['other', 'owner']) {
      entitlements.add(
        SK2Transaction(
          id: owner,
          originalId: owner,
          productId: 'monthly',
          purchaseDate: '0',
          appAccountToken: owner,
        ),
      );
      await sub.start();
      expect(sub.message.contains('其他 ViiTor Cam 账号'), owner == 'other');
    }
    sub.dispose();
    await api.callbacks.close();
    await store.updates.close();
  });

  testWidgets(
    'old account transactions are ignored and failure is displayed from callback',
    (tester) async {
      final store = _Store();
      final api = _Api('owner');
      final sub = AppleSubscriptions(
        '',
        membershipApi: api,
        purchaseStore: store,
      );
      await tester.pump();
      final previous = sub.message;
      store.updates.add([_purchase('other')]);
      await tester.pump();
      expect(sub.message, previous);
      expect(store.finished, isEmpty);
      store.updates.add([_purchase(null)]);
      await tester.pump();
      expect(api.queries, isEmpty);
      api.callbacks.add({'active': false, 'lastStatus': 6});
      await tester.pump();
      expect(sub.message, contains('联系客服'));
      expect(sub.canBuy('monthly'), isTrue);
      sub.dispose();
      await api.callbacks.close();
      await store.updates.close();
    },
  );
}
