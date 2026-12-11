import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

import '../../core/config/app_env.dart';
import 'membership_api.dart';

const storeOnly = kDebugMode && bool.fromEnvironment('APPLE_STORE_ONLY');
const monthlyProductId = 'com.poseguide.viitorcam.membership.monthly.v2';

bool get appleSubscriptionsEnabled =>
    (storeOnly || const bool.fromEnvironment('APPLE_SUBSCRIPTIONS')) &&
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    (storeOnly || Uri.tryParse(AppEnv.apiBaseUrl)?.scheme == 'https');

class AppleSubscriptions extends ChangeNotifier {
  AppleSubscriptions(
    String token, {
    MembershipApi? membershipApi,
    VoidCallback? onUnauthorized,
    InAppPurchase? purchaseStore,
    this.loadEntitlements = SK2Transaction.currentEntitlements,
    this.loadUnfinished = SK2Transaction.unfinishedTransactions,
  }) : store = purchaseStore ?? InAppPurchase.instance,
       api = storeOnly
           ? null
           : membershipApi ??
                 MembershipApi(
                   businessToken: token,
                   onUnauthorized: onUnauthorized,
                   baseUrl: AppEnv.apiBaseUrl,
                 ) {
    listener = store.purchaseStream.listen(
      (updates) {
        for (final purchase in updates) {
          debugPrint(
            '[IAP] event ${purchase.productID} ${purchase.status} ${purchase.purchaseID}',
          );
          queue = queue.then((_) => process(purchase));
        }
      },
      onError: (_) {
        purchasing = false;
        purchaseProduct = null;
        report('暂时无法读取 App Store 交易，请重试。');
      },
    );
    unawaited(refresh(checkUnfinished: true));
  }

  final MembershipApi? api;
  final InAppPurchase store;
  final Future<List<SK2Transaction>> Function() loadUnfinished;
  final Future<List<SK2Transaction>> Function() loadEntitlements;
  late final StreamSubscription<List<PurchaseDetails>> listener;
  Future<void> queue = Future.value();
  Map<String, String> numbers = {};
  List<ProductDetails> products = [];

  /// App Store Connect 的订阅级别，数字越小越高级。未下发的商品不参与档位比较。
  final _tiers = <String, int>{};
  final pending = <String, PurchaseDetails>{};
  final handedOff = <String>{};
  final seen = <String>{};
  String? accountToken;
  StreamSubscription<Map<String, dynamic>>? events;
  Timer? reconnect;
  bool? membershipActive;
  String? activeProduct;
  int? grantStart, grantEnd;
  int? lastBillStatus;
  String intentKey(String product) =>
      'apple.purchase.intent.$accountToken.$product';

  // Keep paid receipts separate from the short-lived intent to open the Apple sheet.
  final _paidProducts = <String, String>{};
  final _failedReceipts = <String>{};
  String get _receiptPrefix => 'apple.paid.$accountToken.';

  Future<void> loadPaidReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    if (closed) return;
    for (final name in prefs.getKeys().where(
      (k) => k.startsWith(_receiptPrefix),
    )) {
      final record = prefs.getStringList(name);
      if (record == null || record.length != 2) continue;
      final id = name.substring(_receiptPrefix.length);
      _paidProducts[id] = record.first;
      if (record.last == 'failed') _failedReceipts.add(id);
    }
  }

  Future<void> rememberPaid(String id, String product) async {
    _paidProducts[id] = product;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList('$_receiptPrefix$id', [
      product,
      _failedReceipts.contains(id) ? 'failed' : 'waiting',
    ])) {
      throw StateError('cannot save Apple transaction');
    }
  }

  Future<void> forgetPaid(String id) async {
    if (!_paidProducts.containsKey(id)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove('$_receiptPrefix$id')) return;
    _paidProducts.remove(id);
    _failedReceipts.remove(id);
  }

  // 未开通会员时任何档位都能买；已开通会员时只允许升到更高档位，换档由 Apple 立即生效。
  /// 清掉本地保存的苹果交易号与购买意图，用于联调时摆脱卡住的旧记录。
  /// 不影响 StoreKit 自身的未完成交易，也不改动服务端权益。
  Future<void> clearLocalPurchases() async {
    final prefs = await SharedPreferences.getInstance();
    final intentPrefix = accountToken == null
        ? null
        : 'apple.purchase.intent.$accountToken.';
    for (final name in prefs.getKeys().toList()) {
      if (name.startsWith(_receiptPrefix) ||
          (intentPrefix != null && name.startsWith(intentPrefix))) {
        await prefs.remove(name);
      }
    }
    _paidProducts.clear();
    _failedReceipts.clear();
    pending.clear();
    seen.clear();
    handedOff.clear();
    purchasing = false;
    purchaseProduct = null;
    lastBillStatus = null;
    report('已清除本地交易记录。');
    notifyListeners();
  }

  /// 联调用：强制结束 StoreKit 里遗留的未完成交易。
  /// 否则同一商品再次购买会被 storekit_duplicate_product_object 拦住。
  /// 只清理本机记录，不改动服务端权益。
  Future<void> discardUnfinishedTransactions() async {
    for (final purchase in pending.values.toList()) {
      try {
        if (purchase.pendingCompletePurchase) {
          await store.completePurchase(purchase);
        }
      } catch (_) {
        // 单笔失败不影响其它交易，留着下次再处理。
      }
    }
    pending.clear();
    seen.clear();
    handedOff.clear();
    _paidProducts.clear();
    _failedReceipts.clear();
    purchasing = false;
    purchaseProduct = null;
    final prefs = await SharedPreferences.getInstance();
    for (final name in prefs.getKeys().toList()) {
      if (name.startsWith(_receiptPrefix)) await prefs.remove(name);
    }
    report('已结束本地遗留的苹果交易。');
    notifyListeners();
  }

  bool canBuy(String product) =>
      purchaseProduct == null &&
      !_paidProducts.containsValue(product) &&
      (membershipActive != true || isUpgrade(product));

  void listenForCallbacks() {
    if (closed || events != null || api == null || api!.unauthorized) return;
    void disconnected() {
      if (closed) return;
      events = null;
      reconnect?.cancel();
      if (!api!.unauthorized) {
        reconnect = Timer(const Duration(seconds: 3), listenForCallbacks);
      }
    }

    events = api!.membershipEvents().listen(
      (state) {
        if (closed) return;
        _statusVersion++;
        _applyStatus(state);
      },
      onError: (Object _) => disconnected(),
      onDone: disconnected,
      cancelOnError: true,
    );
  }

  int _statusVersion = 0;

  Future<void> readMembershipOnEntry() async {
    final client = api;
    if (closed || client == null) return;
    final version = ++_statusVersion;
    try {
      final state = await client.status();
      if (!closed && version == _statusVersion) _applyStatus(state);
    } catch (_) {
      if (!closed && version == _statusVersion && membershipActive == null) {
        report('暂时无法读取会员状态。');
      }
    }
  }

  void _applyStatus(Map<String, dynamic> state) {
    debugPrint('[IAP] status $state');
    membershipActive = state['active'] == true;
    activeProduct = state['productNo'] as String?;
    lastBillStatus = state['lastStatus'] as int?;
    grantStart = state['startAt'] as int?;
    grantEnd = state['endAt'] as int?;
    if (membershipActive == true) {
      // 购买还在进行时保留提示，否则界面会闪一下又变回空的。
      if (!purchasing) {
        report(lastBillStatus == 6 ? '订阅失败，请联系客服。' : '');
      }
      queue = queue.then((_) => finishDelivered());
    } else if (state['lastStatus'] == 5 || state['lastStatus'] == 6) {
      if (lastBillStatus == 6 && _paidProducts.length == 1) {
        final entry = _paidProducts.entries.single;
        _failedReceipts.add(entry.key);
        queue = queue
            .then((_) async {
              if (!closed && _paidProducts.containsKey(entry.key)) {
                await rememberPaid(entry.key, entry.value);
              }
            })
            .catchError((Object _) {
              report('无法保存交易状态。');
            });
      }
      report(state['lastStatus'] == 5 ? '计费已通知退款。' : '订阅失败，请联系客服。');
    } else {
      notifyListeners();
    }
  }

  bool isExpired(SK2PurchaseDetails p) {
    final end = int.tryParse(p.expirationDate ?? '');
    return end != null &&
        end > 0 &&
        end <= DateTime.now().millisecondsSinceEpoch;
  }

  Future<void> finishHistorical() async {
    if (closed || api == null || accountToken == null) return;
    final requests = <Map<String, Object>>[];
    final periods = <(String, int, int), int>{};
    for (final entry in pending.entries) {
      final p = entry.value;
      if (p is! SK2PurchaseDetails ||
          p.appAccountToken?.toLowerCase() != accountToken ||
          !p.pendingCompletePurchase ||
          !isExpired(p)) {
        continue;
      }
      final product = numbers[p.productID];
      final start = int.tryParse(p.transactionDate ?? '');
      final end = int.parse(p.expirationDate!);
      if (product == null || start == null || start <= 0 || start >= end) {
        continue;
      }
      final period = (product, start ~/ 1000, end ~/ 1000);
      periods.update(period, (n) => n + 1, ifAbsent: () => 1);
      requests.add({
        'transactionId': entry.key,
        'productNo': product,
        'startAt': start,
        'endAt': end,
      });
    }
    if (requests.isEmpty) return;
    // Check ambiguity before splitting the StoreKit queue into request batches.
    final unique = requests
        .where(
          (r) =>
              periods[(
                r['productNo'],
                (r['startAt'] as int) ~/ 1000,
                (r['endAt'] as int) ~/ 1000,
              )] ==
              1,
        )
        .toList();
    final unresolved = requests
        .map((r) => r['transactionId'] as String)
        .toSet();
    try {
      for (var i = 0; i < unique.length; i += 100) {
        if (closed) return;
        final batch = unique.skip(i).take(100).toList();
        final results = await api!.historicalPeriods(batch);
        for (final item in batch) {
          if (closed) return;
          final id = item['transactionId'] as String;
          final p = pending[id];
          if (p == null) continue;
          if (results[id] == 'failed') {
            _failedReceipts.add(id);
            await rememberPaid(id, p.productID);
          } else if (results[id] == 'delivered' &&
              !_failedReceipts.contains(id)) {
            try {
              await store.completePurchase(p);
              await forgetPaid(id);
            } catch (_) {
              continue;
            }
            pending.remove(id);
            seen.add(id);
            unresolved.remove(id);
          }
        }
      }
    } catch (_) {
      // Missing evidence or a failed acknowledgement leaves the transaction unfinished.
    }
    if (closed) return;
    debugPrint('[IAP] history unresolved=$unresolved');
    if (unresolved.isNotEmpty) {
      report('旧交易尚未核实，请联系客服核对苹果交易号：${unresolved.join('、')}');
    } else {
      report('已处理过期的苹果交易。');
    }
  }

  Future<void> finishDelivered() async {
    for (final entry in pending.entries.toList()) {
      if (closed || membershipActive != true) return;
      final purchase = entry.value;
      if (numbers[purchase.productID] != activeProduct ||
          purchase is! SK2PurchaseDetails ||
          purchase.appAccountToken?.toLowerCase() != accountToken) {
        continue;
      }
      if (isExpired(purchase)) continue;
      final start = int.tryParse(purchase.transactionDate ?? '');
      final end = int.tryParse(purchase.expirationDate ?? '');
      // Bill timestamps may have second precision. Only finish a transaction
      // whose paid service period the account actually received.
      if (start == null ||
          grantStart == null ||
          grantEnd == null ||
          start ~/ 1000 < grantStart! ~/ 1000 ||
          start >= grantEnd!) {
        continue;
      }
      if (end != null && end ~/ 1000 > grantEnd! ~/ 1000) continue;
      if (end == null &&
          !handedOff.contains(entry.key) &&
          !_paidProducts.containsKey(entry.key)) {
        continue;
      }
      try {
        if (entry.value.pendingCompletePurchase) {
          await store.completePurchase(entry.value);
        }
        await forgetPaid(entry.key);
        pending.remove(entry.key);
        if (!closed) notifyListeners();
      } catch (_) {
        // StoreKit retains unfinished transactions for the next delivery.
      }
    }
  }

  String _message = '';
  String get message {
    if (_paidProducts.isEmpty) return _message;
    final ids = _paidProducts.keys.join('、');
    if (_failedReceipts.isNotEmpty || lastBillStatus == 6) {
      return '苹果付款已成功，会员开通失败，请勿重复付款。请联系客服并提供苹果交易号：$ids';
    }
    if (lastBillStatus == 5) {
      return '苹果付款已成功，计费已通知退款。请勿重复付款，请联系支持核对原单。苹果交易号：$ids';
    }
    return '苹果付款已成功，等待计费确认，请勿重复付款。苹果交易号：$ids';
  }

  bool loading = false;
  bool purchasing = false;
  String? purchaseProduct;
  bool closed = false;

  int? tierOf(String product) => _tiers[product];

  /// 当前生效套餐对应的 App Store 商品 ID。
  String? get activeProductID {
    final product = activeProduct;
    if (product == null) return null;
    for (final entry in numbers.entries) {
      if (entry.value == product) return entry.key;
    }
    return null;
  }

  /// 当前套餐名称，商品信息缺失时返回 null。
  String? get activeProductTitle {
    final id = activeProductID;
    if (id == null) return null;
    for (final product in products) {
      if (product.id == id) return product.title;
    }
    return null;
  }

  bool isCurrentPlan(String product) =>
      membershipActive == true && product == activeProductID;

  /// 目标档位是否高于当前档位。级别数字越小越高级。
  bool isUpgrade(String product) {
    final target = _tiers[product];
    final current = _tiers[activeProductID ?? ''];
    return target != null && current != null && target < current;
  }

  void report(String value) {
    if (closed) return;
    _message = value;
    notifyListeners();
  }

  Future<void> refresh({bool checkUnfinished = false}) async {
    if (loading || closed) return;
    loading = true;
    report('正在读取订阅…');
    try {
      if (storeOnly) {
        if (!await store.isAvailable()) throw StateError('store unavailable');
        final result = await store.queryProductDetails({monthlyProductId});
        products = result.productDetails;
        report(
          products.isEmpty ? 'App Store 未返回月订商品，请核对商品配置。' : 'Apple 沙盒购买测试',
        );
        return;
      }
      accountToken ??= (await api!.purchaseAccount()).toLowerCase();
      if (closed) return;
      await loadPaidReceipts();
      if (closed) return;
      listenForCallbacks();
      final plans = await api!.plans();
      numbers = {
        for (final p in plans)
          p['productId'] as String: p['productNo'] as String,
      };
      _tiers.clear();
      for (final p in plans) {
        final tier = p['tier'];
        if (tier is int && tier > 0) {
          _tiers[p['productId'] as String] = tier;
        }
      }
      if (!await store.isAvailable()) throw StateError('store unavailable');
      final result = numbers.isEmpty
          ? null
          : await store.queryProductDetails(numbers.keys.toSet());
      if (result?.error != null) throw StateError('store query failed');
      products = result?.productDetails ?? [];
      if (closed) return;
      if (message == '正在读取订阅…') report('');
      queue = queue
          .then((_) async {
            if (closed) return;
            if (checkUnfinished &&
                defaultTargetPlatform == TargetPlatform.iOS) {
              final transactions = await loadUnfinished();
              if (closed) return;
              final unfinishedIds = transactions.map((tx) => tx.id).toSet();
              pending.removeWhere(
                (id, p) =>
                    p is SK2PurchaseDetails &&
                    isExpired(p) &&
                    !unfinishedIds.contains(id),
              );
              for (final tx in transactions) {
                if (!numbers.containsKey(tx.productId)) continue;

                pending[tx.id] = SK2PurchaseDetails(
                  productID: tx.productId,
                  purchaseID: tx.id,
                  transactionDate: tx.purchaseDate,
                  expirationDate: tx.expirationDate,
                  status: PurchaseStatus.purchased,
                  verificationData: PurchaseVerificationData(
                    localVerificationData: tx.jsonRepresentation ?? '',
                    serverVerificationData: tx.receiptData ?? '',
                    source: 'app_store',
                  ),
                  appAccountToken: tx.appAccountToken,
                  sk2Transaction: tx,
                );
              }
            }
            for (final p in pending.values.toList()) {
              await process(p);
            }
            await finishHistorical();
          })
          .catchError((Object _) {
            report('未能读取苹果交易，请稍后恢复购买。');
          });
      await queue;
    } catch (_) {
      report('无法读取订阅，请重试。');
    } finally {
      loading = false;
      if (!closed) notifyListeners();
    }
  }

  Future<void> clearIntent(ProductDetails? product) async {
    if (product == null || storeOnly || accountToken == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(intentKey(product.id));
  }

  Future<void> start([ProductDetails? product]) async {
    if (purchasing ||
        closed ||
        (product != null && (loading || !canBuy(product.id)))) {
      return;
    }
    if (!storeOnly && accountToken == null) {
      await refresh(checkUnfinished: true);
      return;
    }
    if (product != null) {
      purchaseProduct = product.id;
      lastBillStatus = null;
    }
    purchasing = true;
    report('等待 App Store 确认…');
    try {
      if (product == null) {
        await store.restorePurchases();
        if (closed) return;
        final entitlements = storeOnly
            ? <SK2Transaction>[]
            : await loadEntitlements();
        final subscriptions = entitlements.where(
          (tx) => numbers.containsKey(tx.productId),
        );
        final onlyOtherAccounts =
            subscriptions.isNotEmpty &&
            subscriptions.every(
              (tx) =>
                  tx.appAccountToken != null &&
                  tx.appAccountToken!.toLowerCase() != accountToken,
            );
        purchasing = false;
        if (onlyOtherAccounts) {
          report('可恢复的订阅关联了其他 ViiTor Cam 账号。请登录购买时使用的账号恢复订阅。');
        } else if (_message == '等待 App Store 确认…') {
          report('已查询可恢复的购买。');
        } else if (!closed) {
          notifyListeners();
        }
      } else {
        if (!storeOnly) {
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setInt(
            intentKey(product.id),
            DateTime.now().millisecondsSinceEpoch,
          )) {
            throw StateError('purchase intent unavailable');
          }
          if (closed) return;
        }
        if (!await store.buyNonConsumable(
          purchaseParam: PurchaseParam(
            productDetails: product,
            applicationUserName: accountToken,
          ),
        )) {
          purchasing = false;
          purchaseProduct = null;
          await clearIntent(product);
          report('App Store 未启动购买，请稍后重试。');
        }
      }
    } on PlatformException catch (error) {
      await clearIntent(product);
      purchasing = false;
      if (product != null) purchaseProduct = null;
      debugPrint(
        'StoreKit ${product?.id ?? 'restore'}: ${error.code} ${error.message ?? ''}',
      );
      if (error.code == 'storekit_duplicate_product_object') {
        await refresh(checkUnfinished: true);
        if (!closed && membershipActive != true && message.isEmpty) {
          report('Apple 账号还有未处理完的月卡交易，本次未发起新购买。如需核对旧交易，请联系客服。');
        }
      } else {
        report('App Store 请求失败（${error.code}），请稍后重试。');
      }
    } catch (error) {
      purchasing = false;
      if (product != null) purchaseProduct = null;
      debugPrint('StoreKit ${product?.id ?? 'restore'}: ${error.runtimeType}');
      report('无法发起购买或恢复，请重试。');
    }
  }

  Future<void> process(PurchaseDetails p) async {
    if (closed) return;
    debugPrint('[IAP] process ${p.productID} ${p.status} ${p.purchaseID}');
    final owner = p is SK2PurchaseDetails
        ? p.appAccountToken?.toLowerCase()
        : null;
    if (owner != null && accountToken != null && owner != accountToken) {
      pending.remove(p.purchaseID);
      return;
    }
    if (p.status == PurchaseStatus.pending) {
      report('交易等待 App Store 确认。');
      return;
    }
    final matchesPurchase =
        purchaseProduct == p.productID && p.status != PurchaseStatus.restored;
    if (matchesPurchase || purchaseProduct == null) purchasing = false;
    if (p.status == PurchaseStatus.error ||
        p.status == PurchaseStatus.canceled) {
      if (matchesPurchase) {
        purchaseProduct = null;
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(intentKey(p.productID));
      }
      report(p.status == PurchaseStatus.canceled ? '购买已取消。' : '购买失败，请重试。');
      return;
    }
    final key = p.purchaseID;
    if (key == null || key.isEmpty) {
      if (matchesPurchase) purchaseProduct = null;
      report('交易缺少编号，请恢复购买。');
      return;
    }
    if (storeOnly) {
      if (p.productID == monthlyProductId) {
        report('App Store 已返回交易 $key，等待后续服务端验证。');
      }
      return;
    }
    if (p is SK2PurchaseDetails &&
        owner != null &&
        owner == accountToken &&
        _paidProducts.containsKey(key)) {
      final raw = p.verificationData.localVerificationData;
      Map? tx;
      try {
        final value = jsonDecode(raw);
        if (value is Map) tx = value;
      } on FormatException {
        // Keep the receipt until StoreKit provides a matching revocation.
      }
      if (tx?['transactionId']?.toString() == key &&
          tx?['productId'] == p.productID &&
          tx?['revocationDate'] != null) {
        try {
          if (p.pendingCompletePurchase) await store.completePurchase(p);
          await forgetPaid(key);
        } catch (_) {
          report('苹果交易状态更新中，请稍后恢复购买。');
          return;
        }
        seen.add(key);
        pending.remove(key);
        report('苹果已撤销这笔交易。苹果交易号：$key');
        return;
      }
    }
    if (seen.contains(key) && !pending.containsKey(key)) return;
    pending[key] = p;
    final number = numbers[p.productID];
    if (number == null || accountToken == null) {
      debugPrint('[IAP] drop: no plan mapping for ${p.productID}');
      return;
    }
    if (owner == null) {
      pending.remove(key);
      if (matchesPurchase) purchaseProduct = null;
      report('这笔历史交易缺少账号标识，请联系支持核对。');
      return;
    }
    if (p is SK2PurchaseDetails && isExpired(p)) return;
    if (!seen.add(key)) {
      await finishDelivered();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (closed) return;
      final intent = intentKey(p.productID);
      final started = prefs.getInt(intent);
      final purchased = int.tryParse(p.transactionDate ?? '');
      bool renewal = false;
      final raw = p.verificationData.localVerificationData;
      if (raw.startsWith('{')) {
        final transaction = jsonDecode(raw);
        renewal =
            transaction is Map && transaction['transactionReason'] == 'RENEWAL';
      }
      final firstSubmission =
          p.status == PurchaseStatus.purchased &&
          !renewal &&
          started != null &&
          purchased != null &&
          purchased >= (started ~/ 1000) * 1000;
      if (!firstSubmission) {
        await finishDelivered();
        return;
      }
      await rememberPaid(key, p.productID);
      if (closed) return;
      notifyListeners();
      final result = await api!.verifyApple(
        number,
        key,
        restore: false,
        accountToken: owner,
      );
      if (prefs.getInt(intent) == started) {
        await prefs.remove(intent);
      }
      if (closed) return;
      if (result == AppleConfirmation.otherAccount) {
        await forgetPaid(key);
        pending.remove(key);
        report('这笔交易属于其他账号。');
        return;
      }
      if (result == AppleConfirmation.accepted) handedOff.add(key);
      if (membershipActive == true && activeProduct == number) {
        report('');
      } else if (lastBillStatus != 5 && lastBillStatus != 6) {
        report(membershipActive == true ? '升级已提交，等待计费确认。' : '等待计费通知。');
      }
      await finishDelivered();
    } catch (_) {
      if (!closed) {
        report(
          membershipActive == true && activeProduct == number
              ? ''
              : '提交结果暂未确认，请保留交易号 $key。',
        );
      }
      seen.remove(key);
    } finally {
      if (matchesPurchase) purchaseProduct = null;
      if (!closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    closed = true;
    reconnect?.cancel();
    events?.cancel();
    listener.cancel();
    api?.close();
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

class MembershipPageEntry extends StatefulWidget {
  const MembershipPageEntry({super.key, required this.child});
  final Widget child;

  @override
  State<MembershipPageEntry> createState() => _MembershipPageEntryState();
}

class _MembershipPageEntryState extends State<MembershipPageEntry> {
  AppleSubscriptions? account;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = context
        .dependOnInheritedWidgetOfExactType<AppleSubscriptionScope>()
        ?.notifier;
    if (current == account) return;
    account = current;
    if (current != null) unawaited(current.readMembershipOnEntry());
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
    return MembershipPageEntry(
      child: Scaffold(
        appBar: AppBar(title: const Text('会员订阅')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (sub.membershipActive != null)
              Text(
                sub.membershipActive!
                    ? _activePlanLabel(sub)
                    : '当前未开通会员',
              ),
            if (sub.message.isNotEmpty) Text(sub.message),
            if (!sub.loading && sub.products.isEmpty) const Text('暂无可售订阅'),
            for (final product in sub.products)
              ListTile(
                title: Text(product.title),
                subtitle: Text(
                  sub.isUpgrade(product.id)
                      ? '${product.price} · 升级后立即生效，剩余时间由 Apple 按比例退还'
                      : product.price,
                ),
                trailing: sub.canBuy(product.id)
                    ? TextButton(
                        onPressed: busy ? null : () => sub.start(product),
                        child: Text(sub.isUpgrade(product.id) ? '升级' : '订阅'),
                      )
                    : sub.isCurrentPlan(product.id)
                    ? const Text('当前套餐')
                    : null,
              ),
            if (sub.membershipActive == true &&
                !sub.products.any((product) => sub.canBuy(product.id)))
              const Text('更换套餐或取消请在 App Store 的「管理订阅」中操作。'),
            // 联调用：即使购买流程卡住也要能点，否则无法自救。
            if (kDebugMode)
              TextButton(
                onPressed: () => sub.clearLocalPurchases(),
                child: const Text('清除本地交易记录'),
              ),
            if (kDebugMode)
              TextButton(
                onPressed: () => sub.discardUnfinishedTransactions(),
                child: const Text('结束未完成的苹果交易'),
              ),
            TextButton(
              onPressed: busy ? null : () => sub.start(),
              child: const Text('恢复购买'),
            ),
            TextButton(
              onPressed: busy ? null : () => sub.refresh(checkUnfinished: true),
              child: const Text('刷新'),
            ),
          ],
        ),
      ),
    );
  }
}

String _activePlanLabel(AppleSubscriptions sub) {
  final title = sub.activeProductTitle;
  final end = sub.grantEnd;
  if (title == null) return '会员有效';
  return end == null ? '当前套餐：$title' : '当前套餐：$title，有效期至 ${_day(end)}';
}

String _day(int millis) {
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
