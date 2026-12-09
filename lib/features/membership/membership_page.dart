import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'membership_api.dart';
export 'apple_subscriptions.dart'
    show appleSubscriptionsEnabled, AppleSubscriptionPage;
import '../auth/account_service.dart';
import '../../core/config/app_env.dart';

const enableGinMembership =
    kDebugMode && bool.fromEnvironment('GIN_SUBSCRIPTION_DEMO');

class MembershipPage extends StatefulWidget {
  const MembershipPage({super.key});
  @override
  State<MembershipPage> createState() => _MembershipPageState();
}

class _MembershipPageState extends State<MembershipPage> {
  late final api = AppEnv.apiBaseUrl.isEmpty
      ? MembershipApi()
      : MembershipApi(
          businessToken: account.businessToken!,
          fixtureOwner: account.session!.uid,
          baseUrl: AppEnv.apiBaseUrl,
        );
  List<Map<String, dynamic>> plans = [];
  Map<String, dynamic>? membership;
  bool busy = true;
  String? message;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({String? product, bool restore = false}) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (product != null) await api.submit(product, restore: restore);
      final offers = await api.plans();
      final status = await api.status();
      if (!mounted) return;
      setState(() {
        plans = offers;
        membership = status;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => message = restore
              ? '恢复失败，请确认该测试账号购买过此套餐，并检查本地服务。'
              : '请求失败，请检查 Gin 和模拟支付服务，再刷新重试。',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = membership?['endAt'] as int?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('会员联调'),
        actions: [
          IconButton(
            onPressed: busy ? null : () => load(),
            tooltip: '刷新会员状态',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('本地测试账号 · 模拟购买'),
          if (membership != null)
            Text(
              membership!['active'] == true
                  ? '会员有效至 ${DateTime.fromMillisecondsSinceEpoch(end!).toLocal()}'
                  : '当前未开通会员',
            ),
          if (membership?['sync'] == 'cached') const Text('暂时无法核对，显示上次确认的状态'),
          if (busy) const LinearProgressIndicator(),
          if (message != null) Text(message!),
          if (!busy && message == null && plans.isEmpty) const Text('暂无可售套餐'),
          for (final plan in plans)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(plan['productName'] as String),
              subtitle: Text(
                '${plan["currency"]} ${((plan["amount"] as num) / 100).toStringAsFixed(2)}',
              ),
              trailing: Wrap(
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => load(product: plan['productNo']),
                    child: const Text('模拟购买'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => load(product: plan['productNo'], restore: true),
                    child: const Text('恢复'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
