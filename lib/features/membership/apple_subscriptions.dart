import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/config/app_env.dart';
import 'membership_api.dart';

bool get appleSubscriptionsEnabled =>
    const bool.fromEnvironment('APPLE_SUBSCRIPTIONS') &&
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    Uri.tryParse(AppEnv.apiBaseUrl)?.scheme == 'https';

class AppleSubscriptions extends ChangeNotifier {
  AppleSubscriptions(String token)
    : api = MembershipApi(businessToken: token, baseUrl: AppEnv.apiBaseUrl) {
    listener = store.purchaseStream.listen((updates) {
      for (final purchase in updates) {
        queue = queue.then((_) => process(purchase));
      }
    }, onError: (_) => report('暂时无法读取 App Store 交易，请重试。'));
    unawaited(refresh());
  }

  final MembershipApi api;
  final store = InAppPurchase.instance;
  late final StreamSubscription<List<PurchaseDetails>> listener;
  Future<void> queue = Future.value();
  Map<String, String> numbers = {};
  List<ProductDetails> products = [];
  final pending = <String, PurchaseDetails>{};
  String message = '';
  bool loading = false;
  bool purchasing = false;
  bool closed = false;

  void report(String value) {
    if (closed) return;
    message = value;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (loading || closed) return;
    loading = true;
    report('正在读取订阅…');
    try {
      final plans = await api.plans();
      numbers = {
        for (final p in plans)
          p['productId'] as String: p['productNo'] as String,
      };
      if (!await store.isAvailable()) throw StateError('store unavailable');
      final result = numbers.isEmpty
          ? null
          : await store.queryProductDetails(numbers.keys.toSet());
      if (result?.error != null) throw StateError('store query failed');
      products = result?.productDetails ?? [];
      final status = await api.status();
      report(status['active'] == true ? '会员有效' : '当前未开通会员');
      for (final purchase in pending.values.toList()) {
        queue = queue.then((_) => process(purchase));
      }
    } catch (_) {
      report('无法读取订阅，请检查网络和商品配置后刷新。');
    } finally {
      loading = false;
      if (!closed) notifyListeners();
    }
  }

  Future<void> start([ProductDetails? product]) async {
    if (purchasing || closed) return;
    purchasing = true;
    report('等待 App Store 确认…');
    try {
      if (product == null) {
        await store.restorePurchases();
        purchasing = false;
        report('已查询可恢复的购买。');
      } else if (!await store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      )) {
        throw StateError('purchase unavailable');
      }
    } catch (_) {
      purchasing = false;
      report('无法发起购买或恢复，请重试。');
    }
  }

  Future<void> process(PurchaseDetails p) async {
    if (closed) return;
    if (p.status == PurchaseStatus.pending) {
      report('交易等待 App Store 确认。');
      return;
    }
    purchasing = false;
    if (p.status == PurchaseStatus.error ||
        p.status == PurchaseStatus.canceled) {
      report(p.status == PurchaseStatus.canceled ? '购买已取消。' : '购买失败，请重试。');
      return;
    }
    final key = p.purchaseID;
    if (key == null) {
      report('交易缺少编号，请恢复购买。');
      return;
    }
    pending[key] = p;
    try {
      final number = numbers[p.productID];
      final proof = p.verificationData.serverVerificationData;
      if (number == null || proof.isEmpty) {
        throw StateError('missing product or proof');
      }
      final verified = await api.verifyApple(
        number,
        proof,
        key,
        restore: p.status == PurchaseStatus.restored,
      );
      if (!verified || closed) throw StateError('awaiting verification');
      if (p.pendingCompletePurchase) await store.completePurchase(p);
      pending.remove(key);
      report('交易已确认，请刷新查看会员状态。');
    } catch (_) {
      report('交易尚待服务端确认，可刷新重试。');
    }
  }

  @override
  void dispose() {
    closed = true;
    listener.cancel();
    api.close();
    super.dispose();
  }
}

class AppleSubscriptionScope extends InheritedNotifier<AppleSubscriptions> {
  const AppleSubscriptionScope({
    super.key,
    required super.notifier,
    required super.child,
  });
}

class AppleSubscriptionPage extends StatelessWidget {
  const AppleSubscriptionPage({super.key});
  @override
  Widget build(BuildContext context) {
    final sub = context
        .dependOnInheritedWidgetOfExactType<AppleSubscriptionScope>()
        ?.notifier;
    if (sub == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('会员订阅')),
        body: const Center(child: Text('订阅尚未开放')),
      );
    }
    final busy = sub.loading || sub.purchasing;
    return Scaffold(
      appBar: AppBar(title: const Text('会员订阅')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(sub.message),
          if (!sub.loading && sub.products.isEmpty) const Text('暂无可售订阅'),
          for (final product in sub.products)
            ListTile(
              title: Text(product.title),
              subtitle: Text(product.price),
              trailing: TextButton(
                onPressed: busy ? null : () => sub.start(product),
                child: const Text('订阅'),
              ),
            ),
          TextButton(
            onPressed: busy ? null : () => sub.start(),
            child: const Text('恢复购买'),
          ),
          TextButton(
            onPressed: busy ? null : sub.refresh,
            child: const Text('刷新'),
          ),
        ],
      ),
    );
  }
}
