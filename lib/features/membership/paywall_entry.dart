import 'subscription_strings.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_log.dart';
import '../catalog.dart';
import 'apple_subscriptions.dart';

enum PaywallEntry { onboarding, pose, guide, filter, membership, renewal }

AppleSubscriptions? subscriptionsOf(BuildContext context) =>
    context.getInheritedWidgetOfExactType<AppleSubscriptionScope>()?.notifier;

final _inFlight = <AppleSubscriptions>{};
const onboardingWallSeen = 'paywall.onboarding.shown.v1';
bool paywallInProgress(AppleSubscriptions sub) => _inFlight.contains(sub);

bool lockedPose(Pose pose) =>
    pose.category != '自定义' && pose.id != Pose.formal.first.id;

Future<void> openPose(
  BuildContext context,
  Pose pose, {
  bool guide = false,
  int? plan,
}) async {
  final locked = lockedPose(pose) && subscriptionsOf(context) != null;
  if (locked &&
      !await enterPaywall(
        context,
        guide ? PaywallEntry.guide : PaywallEntry.pose,
      )) {
    return;
  }
  if (!context.mounted) return;
  final camera = guide || locked;
  await context.push(
    '/${camera ? 'camera' : 'pose'}/${pose.id}${plan == null ? '' : '?plan=$plan'}',
  );
}

Future<bool> enterPaywall(BuildContext context, PaywallEntry entry) async {
  final sub = subscriptionsOf(context);
  if (sub == null || !_inFlight.add(sub)) return false;
  final router = GoRouter.maybeOf(context);
  final uri = router?.routerDelegate.currentConfiguration.uri;
  final nav =
      router?.routerDelegate.navigatorKey.currentState ?? Navigator.of(context);
  bool current() =>
      context.mounted &&
      !sub.closed &&
      ModalRoute.of(context)?.isCurrent != false &&
      router?.routerDelegate.currentConfiguration.uri == uri;
  try {
    final active = await sub.verifyPaywallEntry();
    if (!context.mounted || !current()) return false;
    if (active == null || sub.transactionPending) {
      if (entry != PaywallEntry.onboarding) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              sub.transactionPending
                  ? (sub.message.isEmpty
                        ? subscriptionText('正在确认已有交易，请稍后再试。')
                        : sub.message)
                  : subscriptionText('暂时无法核验订阅，请稍后重试。'),
            ),
          ),
        );
      }
      return false;
    }
    final manage = active == true && entry == PaywallEntry.membership;

    if (entry == PaywallEntry.onboarding) {
      final prefs = await SharedPreferences.getInstance();
      const key = onboardingWallSeen;
      if (!current() || prefs.getBool(key) == true) return false;
      if (!await prefs.setBool(key, true) || !current()) return false;
    }
    if (active == true && !manage) return true;
    final before = sub.activeProduct;
    final route = MaterialPageRoute<bool>(
      settings: RouteSettings(name: '/subscription/${entry.name}'),
      builder: (_) => switch (entry) {
        PaywallEntry.onboarding => const OnboardingSubscriptionPage(),
        PaywallEntry.pose || PaywallEntry.guide => const PoseSubscriptionPage(),
        PaywallEntry.filter => const FilterSubscriptionPage(),
        PaywallEntry.membership ||
        PaywallEntry.renewal => const AppleSubscriptionPage(),
      },
    );
    void updated() {
      if (sub.membershipActive != true ||
          (manage && before == sub.activeProduct)) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isCurrent && !sub.closed && sub.membershipActive == true) {
          nav.pop(true);
        }
      });
    }

    sub.addListener(updated);
    try {
      AppLog.event('paywall_view', entry.name);
      return await nav.push(route) == true;
    } finally {
      sub.removeListener(updated);
    }
  } finally {
    _inFlight.remove(sub);
  }
}
