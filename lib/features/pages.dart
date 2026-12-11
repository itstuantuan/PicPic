import 'home_strings.dart';
import 'language_settings.dart';
import 'confirmation_dialog.dart';

import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'onboarding.dart' as intro;
import 'auth/account_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'auth/agreement_link.dart';

import 'membership/apple_subscriptions.dart' show AppleSubscriptionScope;
import 'membership/membership_page.dart';
import 'membership/paywall_entry.dart';
import 'catalog.dart';
import 'notebook.dart';

void _openMembership(BuildContext context) {
  if (subscriptionsOf(context) != null) {
    enterPaywall(context, PaywallEntry.membership);
    return;
  }
  // Present above the tab shell, within the signed-in account's router.
  final navigator = GoRouter.maybeOf(context)?.routerDelegate.navigatorKey.currentState ??
      Navigator.of(context);
  navigator.push(MaterialPageRoute<void>(
    builder: (_) => enableGinMembership && !appleSubscriptionsEnabled
        ? const MembershipPage()
        : const AppleSubscriptionPage(),
  ));
}

const categories = ['全部', '站姿', '坐姿', '自拍', '旅行', '朋友'];
const inset = EdgeInsets.fromLTRB(16, 8, 16, 24);
const cardColor = Color(0xff272726);
Widget heading(String s) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 12),
  child: Text(
    s,
    style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
  ),
);
Widget sectionTitle(String s) =>
    Text(s, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
Widget surface(Widget child) => DecoratedBox(
  decoration: BoxDecoration(
    color: cardColor,
    borderRadius: BorderRadius.circular(16),
  ),
  child: child,
);
Widget entry(IconData icon, String title, VoidCallback action) => ListTile(
  leading: Icon(icon),
  title: Text(title),
  trailing: const Icon(Icons.chevron_right),
  onTap: action,
);

class PoseCard extends StatelessWidget {
  const PoseCard(this.p, {super.key});
  final Pose p;
  @override
  Widget build(BuildContext c) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: () => openPose(c, p),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SizedBox(
            width: double.infinity,
            child: surface(
              Padding(
                padding: const EdgeInsets.all(12),
                child: PoseImage(p, thumbnail: true),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          '${p.category}  ·  ${p.people} 人',
          style: Theme.of(c).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

Widget strip(List<Pose> list) => SizedBox(
  height: 178,
  child: ListView.separated(
    scrollDirection: Axis.horizontal,
    itemCount: list.length,
    separatorBuilder: (_, _) => const SizedBox(width: 10),
    itemBuilder: (_, i) => SizedBox(width: 125, child: PoseCard(list[i])),
  ),
);
List<Pose> used(NotebookData data, {bool popular = false}) {
  final rows = [...data.uses];
  if (popular) {
    rows.sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));
  }
  return rows
      .map((r) => Pose.find(r['id'] as String))
      .whereType<Pose>()
      .toList();
}

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, this.interactiveLogin = false});
  final bool interactiveLogin;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const ink = Color(0xff5a1423);
  String filter = '全部';
  final scroll = ScrollController();
  final bannerSection = GlobalKey();
  GoRouter? homeRouter;
  bool atHome = false;
  bool firstVisit = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (homeRouter == router) return;
    homeRouter?.routeInformationProvider.removeListener(homeChanged);
    homeRouter = router;
    router?.routeInformationProvider.addListener(homeChanged);
    homeChanged();
  }

  void homeChanged() {
    final home = homeRouter?.routeInformationProvider.value.uri.path == '/';
    if (home && !atHome) {
      final interactive = firstVisit && widget.interactiveLogin;
      firstVisit = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && atHome) checkHome(interactive);
      });
    }
    atHome = home;
  }

  Future<void> checkHome(bool interactive) async {
    final sub = subscriptionsOf(context);
    if (sub == null) return;
    if (interactive) {
      String? raw;
      try {
        raw = await intro.onboardingStorage.read(key: intro.profileKey);
      } on PlatformException {
        return;
      }
      if (!mounted || !atHome) return;
      if (raw != null && jsonDecode(raw)['subscriptionIntro'] == true) {
        final prefs = await SharedPreferences.getInstance();
        if (!mounted || !atHome) return;
        if (prefs.getBool(onboardingWallSeen) != true) {
          await enterPaywall(context, PaywallEntry.onboarding);
          return;
        }
      }
    }
    final active = await sub.verifyPaywallEntry();
    final end = sub.expiredAt;
    if (active != false || end == null || sub.transactionPending || !sub.transactionsChecked) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'paywall.expiry.${sub.accountToken}';
    if (!mounted || !atHome || paywallInProgress(sub) || prefs.getInt(key) == end || sub.membershipActive != false) return;
    if (!await prefs.setInt(key, end) || !mounted || !atHome || paywallInProgress(sub) || sub.membershipActive != false) return;
    final tr = appLanguage.value.translate;
    final renew = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          tr(
            '会员已到期',
            'Membership expired',
            '會員已到期',
            'メンバーシップの有効期限が切れました',
            '멤버십이 만료되었습니다',
          ),
        ),
        content: Text(
          tr(
            '你仍可使用免费姿势和滤镜，已保存的照片也可以继续查看。',
            'You can still use free poses and filters and view your saved photos.',
            '你仍可使用免費姿勢和濾鏡，並查看已儲存的照片。',
            '無料のポーズやフィルター、保存済みの写真は引き続き利用できます。',
            '무료 포즈와 필터를 계속 이용하고 저장한 사진도 볼 수 있어요.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(
              tr(
                '继续免费使用',
                'Continue for free',
                '繼續免費使用',
                '無料で続ける',
                '무료로 계속 이용',
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              tr('续订会员', 'Renew membership', '續訂會員', 'メンバーシップを更新', '멤버십 갱신'),
            ),
          ),
        ],
      ),
    );
    if (renew == true && mounted && atHome)
      await enterPaywall(context, PaywallEntry.renewal);
  }

  @override
  void dispose() {
    homeRouter?.routeInformationProvider.removeListener(homeChanged);
    scroll.dispose();
    super.dispose();
  }

  void selectFilter(String label) {
    if (label == filter) return;
    final height = bannerSection.currentContext?.size?.height;
    if (height != null && scroll.offset > height) scroll.jumpTo(height);
    setState(() => filter = label);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(notebookProvider.notifier);
    return ValueListenableBuilder(
      valueListenable: appLanguage,
      builder: (context, lang, _) => home(context, lang),
    );
  }

  Widget home(BuildContext context, AppLanguage lang) {
    const catalog = Pose.formal;
    const filters = categories;
    final poses = catalog
        .where((p) => filter == '全部' || p.category == filter)
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xfffdf6ef),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                key: bannerSection,
                padding: const EdgeInsets.symmetric(horizontal: 23),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SvgPicture.asset(
                          'assets/home_wordmark.svg',
                          width: 139,
                          height: 28,
                          semanticsLabel: 'ViiTor Cam',
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .26,
                      ),
                      child: AspectRatio(
                        aspectRatio: 344 / 190,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Semantics(
                            image: true,
                            label:
                                '${lang.featured} · ${lang.stairs} · ${lang.tryPose}',
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.asset(
                                  'assets/home_banner.png',
                                  fit: BoxFit.fill,
                                  excludeFromSemantics: true,
                                ),
                                if (lang != AppLanguage.simplified)
                                  ExcludeSemantics(
                                    child: DecoratedBox(
                                      decoration: const BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            Color(0xffecd7c7),
                                            Color(0xffd6b9a7),
                                            Color(0x00d6b9a7),
                                          ],
                                          stops: [0, .52, .66],
                                        ),
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: FractionallySizedBox(
                                          widthFactor: .53,
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              left: 18,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    lang.featured,
                                                    style: const TextStyle(
                                                      color: ink,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    lang.stairs,
                                                    style: const TextStyle(
                                                      color: ink,
                                                      fontSize: 20,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            20,
                                                          ),
                                                      border: Border.all(
                                                        color: ink,
                                                      ),
                                                    ),
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 3,
                                                          ),
                                                      child: Text(
                                                        '${lang.tryPose} ›',
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          color: ink,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            PinnedHeaderSliver(
              child: ColoredBox(
                color: intro.paper,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 23),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        lang.discover,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 16,
                          height: 20 / 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 30,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: filters.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, index) {
                            final label = filters.elementAt(index);
                            final active = label == filter;
                            return Semantics(
                              selected: active,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(56, 30),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  foregroundColor: active ? Colors.white : ink,
                                  backgroundColor: active
                                      ? ink
                                      : const Color(0xfff2ece8),
                                ),
                                onPressed: () => selectFilter(label),
                                child: Text(
                                  lang.homeLabel(label),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                23,
                0,
                23,
                76 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 20,
                  mainAxisSpacing: 20,
                  childAspectRatio: 162 / 220,
                ),
                itemCount: poses.length,
                itemBuilder: (_, index) {
                  final pose = poses[index];
                  return Material(
                    color: const Color(0xfff0e1d6),
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => openPose(context, pose),
                      child: Ink(
                        decoration: BoxDecoration(
                          image: DecorationImage(
                            image: ResizeImage(
                              AssetImage(pose.asset),
                              width: 512,
                            ),
                            fit: BoxFit.cover,
                            alignment: pose.id == 'formal-friends05'
                                ? Alignment.centerLeft
                                : Alignment.center,
                          ),
                        ),
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 9),
                            child: Text(
                              lang.homeLabel(pose.title),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: ink,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key, required this.initial});
  final String initial;
  @override
  ConsumerState<BrowsePage> createState() => _BrowseState();
}

class _BrowseState extends ConsumerState<BrowsePage> {
  late String filter = widget.initial;
  String query = '';
  bool popular = false;
  @override
  Widget build(BuildContext c) {
    final data = ref.watch(notebookProvider).asData?.value;
    final counts = {
      for (final r in data?.uses ?? <Map<String, Object?>>[])
        r['id']: r['count'] as int,
    };
    final catalog = {'收藏', '最近'}.contains(filter)
        ? Pose.values
        : Pose.selectable;
    final list = catalog.where((p) {
      final matches = switch (filter) {
        '全部' => true,
        '收藏' => data?.favorites.contains(p.id) ?? false,
        '最近' => counts.containsKey(p.id),
        _ => p.category == filter,
      };
      return matches &&
          [
            p.title,
            p.category,
            p.scene,
            ...p.steps,
          ].join(' ').contains(query.trim());
    }).toList();
    if (popular) {
      list.sort((a, b) => (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0));
    } else if (filter == '最近' && data != null) {
      final recent = used(data);
      list.sort((a, b) => recent.indexOf(a).compareTo(recent.indexOf(b)));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initial),
        actions: [
          IconButton(
            tooltip: '按本机使用次数排序',
            isSelected: popular,
            icon: const Icon(Icons.sort),
            selectedIcon: const Icon(Icons.trending_up),
            onPressed: () => setState(() => popular = !popular),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              onChanged: (s) => setState(() => query = s),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索动作或场景',
              ),
            ),
          ),
          SizedBox(
            height: 58,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final s in {...categories, '收藏', '最近', widget.initial})
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: Text(s),
                      selected: filter == s,
                      onSelected: (_) => setState(() => filter = s),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('暂无匹配姿势'))
                : GridView.builder(
                    padding: inset,
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 190,
                          mainAxisExtent: 215,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 15,
                        ),
                    itemCount: list.length,
                    itemBuilder: (_, i) => PoseCard(list[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

class PoseDetail extends StatelessWidget {
  const PoseDetail(this.p, {super.key});
  final Pose p;

  @override
  Widget build(BuildContext c) {
    const brand = Color(0xff5b1423);
    return Scaffold(
      backgroundColor: intro.paper,
      appBar: AppBar(
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        backgroundColor: intro.paper,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 60,
        leadingWidth: 76,
        leading: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: IconButton(
            tooltip: '关闭',
            onPressed: () => c.pop(),
            icon: SvgPicture.asset(
              'assets/camera/close.svg',
              width: 24,
              colorFilter: const ColorFilter.mode(brand, BlendMode.srcIn),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(23, 14, 23, 20),
        children: [
          Center(
            child: SizedBox(
              width: 250.364,
              child: AspectRatio(
                aspectRatio: 250.364 / 340,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22.667),
                  child: p.svg == null && p.asset.endsWith('.webp')
                      ? Image.asset(p.asset, fit: BoxFit.cover)
                      : PoseImage(p),
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text(
            p.title,
            style: const TextStyle(
              color: brand,
              fontSize: 20,
              height: 1.2,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            p.id == 'formal-stand01' ? '光落在肩线，站姿自然舒展。' : p.advice,
            style: const TextStyle(
              color: Color(0xff79696c),
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, thickness: 1, color: Color(0xffe8dcd7)),
          const SizedBox(height: 14),
          for (final (i, step) in p.steps.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xfff3edeb),
                  ),
                  child: Text(
                    (i + 1).toString().padLeft(2, '0'),
                    style: const TextStyle(
                      color: intro.ink,
                      fontSize: 11,
                      height: 18 / 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    step,
                    style: const TextStyle(
                      color: intro.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(23, 8, 23, 20),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: brand,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () => openPose(c, p, guide: true),
            child: const Text('试试这个姿势'),
          ),
        ),
      ),
    );
  }
}

class CreatePage extends StatelessWidget {
  const CreatePage({super.key});
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('创作')),
    body: ListView(
      padding: inset,
      children: [
        entry(Icons.accessibility_new, '自定义姿势', () => c.push('/custom')),
        entry(Icons.photo_filter, '照片 Studio', () => c.push('/ai/edit')),
        entry(Icons.landscape_outlined, '场景推荐', () => c.push('/ai/scene')),
        entry(Icons.history, '生成历史', () => c.push('/ai/history')),
      ],
    ),
  );
}

Future<bool?> confirmLogout(
  BuildContext context, {
  bool cancelAccount = false,
}) {
  final tr = appLanguage.value.translate;
  return showConfirmationDialog(
    context,
    title: cancelAccount
        ? tr('是否注销账号？', 'Cancel this account?', '是否註銷帳號？', 'アカウントを削除しますか？', '계정을 삭제할까요?')
        : tr('确定要退出当前账号吗？', 'Sign out of this account?', '確定要登出目前的帳號嗎？', 'ログアウトしますか？', '로그아웃할까요?'),
    cancelLabel: tr('取消', 'Cancel', '取消', 'キャンセル', '취소'),
    confirmLabel: tr('确定', cancelAccount ? 'Confirm' : 'Sign out', '確定', '確認', '확인'),
  );
}

String maskedProfilePhone(String? value) {
  final compact = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
  final phone = compact.replaceFirst(
    RegExp(r'^(?:\+86|0086|86)(?=1\d{10}$)'),
    '',
  );
  if (phone.length < 7) return '';
  return phone.replaceRange(3, phone.length - 4, '  • • • •  ');
}

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});
  @override
  ConsumerState<ProfilePage> createState() => _ProfileState();
}

class _ProfileState extends ConsumerState<ProfilePage> {
  late final packageInfo = PackageInfo.fromPlatform();
  String tr(String zh, String en, String tw, String ja, String ko) =>
      appLanguage.value.translate(zh, en, tw, ja, ko);

  Future<void> openAgreement(String url) async {
    if (!await launchAgreement(url) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('无法打开链接，请稍后重试', 'Unable to open the link. Please try again.', '無法開啟連結，請稍後重試', 'リンクを開けませんでした', '링크를 열 수 없습니다'),
          ),
        ),
      );
    }
  }

  Future<void> logout({bool cancelAccount = false}) async {
    if (await confirmLogout(
              context,
              cancelAccount: cancelAccount,
            ) ==
            true &&
        mounted) {
      ref.read(logoutProvider)?.call();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(valueListenable: appLanguage, builder: (c, language, _) => profile(c, language));

  Widget profile(BuildContext c, AppLanguage language) {
    final active =
        c
            .dependOnInheritedWidgetOfExactType<AppleSubscriptionScope>()
            ?.notifier
            ?.membershipActive ==
        true;
    final memberStatus = active
        ? tr('会员有效', 'Membership active', '會員有效', 'メンバーシップ有効', '멤버십 이용 중')
        : tr('升级会员', 'Upgrade', '升級會員', 'アップグレード', '업그레이드');
    const labelStyle = TextStyle(
      color: Color(0xff5a1423),
      fontSize: 14,
      height: 22 / 14,
      fontWeight: FontWeight.w600,
    );
    Widget group(
      List<Widget> children, {
      Color color = const Color(0xfff4e6e0),
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      ),
    );
    Widget row(
      String label,
      VoidCallback? onTap, {
      Widget? trailing,
      String? caption,
      bool divider = false,
    }) => InkWell(
      onTap: onTap,
      child: SizedBox(
        height: caption == null ? 52 : 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: divider
                  ? const Border(bottom: BorderSide(color: Color(0x335a1423)))
                  : null,
            ),
            child: Row(
              children: [
                if (caption != null) ...[
                  SvgPicture.asset(
                    'assets/onboarding/profile-sparkles.svg',
                    width: 23,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: labelStyle),
                      if (caption != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          caption,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: Color(0xff79696c),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                trailing ??
                    SvgPicture.asset(
                      'assets/onboarding/profile-chevron.svg',
                      width: 18,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
    return Theme(
      data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: intro.ink)),
      child: Scaffold(
        backgroundColor: intro.paper,
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              23,
              6,
              23,
              24 + MediaQuery.paddingOf(c).bottom,
            ),
            children: [
              Semantics(
                button: true,
                label: active
                    ? 'ViiTorCam Plus，$memberStatus'
                    : memberStatus,
                child: GestureDetector(
                  onTap: () => _openMembership(c),
                  child: _ProfileMembershipCard(status: memberStatus),
                ),
              ),
              const SizedBox(height: 20),
              group([
                row(
                  tr('我的拍照方案', 'My photo plan', '我的拍照方案', 'マイ撮影プラン', '내 촬영 플랜'),
                  () => c.push('/my-photo-plan'),
                  caption: tr('发现适合自己的拍照方式', 'Find your photography style', '探索適合自己的拍照方式', '自分に合った撮り方を見つけよう', '나에게 맞는 촬영 스타일 찾기'),
                ),
              ], color: const Color(0xfff3edeb)),
              group([
                row(language.title, () {
                  final nav = GoRouter.maybeOf(c)?.routerDelegate.navigatorKey.currentState ?? Navigator.of(c);
                  nav.push(MaterialPageRoute<void>(builder: (_) => const LanguageSettingsPage()));
                }, trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(language.label, style: const TextStyle(color: Color(0xff79696c), fontSize: 13)),
                  const SizedBox(width: 6),
                  SvgPicture.asset('assets/onboarding/profile-chevron.svg', width: 18),
                ])),
              ], color: const Color(0xfff7ebe6)),
              group([
                row(
                  tr('隐私政策', 'Privacy policy', '隱私權政策', 'プライバシーポリシー', '개인정보 처리방침'),
                  () => openAgreement(loginPrivacyUrl),
                  divider: true,
                ),
                row(
                  tr('用户协议', 'Terms of service', '使用者協議', '利用規約', '이용약관'),
                  () => openAgreement(loginTermsUrl),
                ),
              ]),
              group([
                row(
                  tr('账号信息', 'Account', '帳號資訊', 'アカウント情報', '계정 정보'),
                  null,
                  divider: ref.watch(logoutProvider) != null,
                  trailing: Text(
                    maskedProfilePhone(account.session?.phone),
                    style: const TextStyle(
                      color: Color(0xff79696c),
                      fontSize: 14,
                    ),
                  ),
                ),
                if (ref.watch(logoutProvider) != null) ...[
                  row(
                    tr('退出登录', 'Sign out', '登出', 'ログアウト', '로그아웃'),
                    logout,
                    divider: true,
                    trailing: SvgPicture.asset(
                      'assets/onboarding/profile-logout.svg',
                      width: 16,
                    ),
                  ),
                  row(
                    tr('注销账号', 'Cancel account', '註銷帳號', 'アカウント削除', '계정 삭제'),
                    () => logout(cancelAccount: true),
                  ),
                ],
              ]),
              FutureBuilder<PackageInfo>(
                future: packageInfo,
                builder: (context, snapshot) {
                  final version = snapshot.data?.version;
                  final uid = account.session?.uid;
                  final fields = [
                    if (version != null && version.isNotEmpty)
                      "${tr('版本号', 'Version', '版本號', 'バージョン', '버전')} $version",
                    if (uid != null && uid.isNotEmpty)
                      "${tr('用户 ID', 'User ID', '使用者 ID', 'ユーザー ID', '사용자 ID')} $uid",
                  ];
                  return Text(
                    fields.join('  ·  '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: intro.ink,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileMembershipCard extends StatelessWidget {
  const _ProfileMembershipCard({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: const Color(0xff710014),
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/onboarding/membership-wine.png',
                fit: BoxFit.fill,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ViiTorCam Plus→',
                          style: TextStyle(
                            color: Color(0xfff0d7af),
                            fontSize: 14,
                            height: 20 / 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          status,
                          style: const TextStyle(
                            color: Color(0xffe6cba5),
                            fontSize: 12,
                            height: 14 / 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 50),
                ],
              ),
            ),
            Positioned(
              right: 18,
              top: 0,
              bottom: 0,
              child: Center(
                child: Image.asset(
                  'assets/onboarding/membership-mark.png',
                  width: 50,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SavedPhotoPlanPage extends StatefulWidget {
  const SavedPhotoPlanPage({super.key});
  @override
  State<SavedPhotoPlanPage> createState() => _SavedPlanState();
}

class _SavedPlanState extends State<SavedPhotoPlanPage> {
  late final profile = intro.onboardingStorage
      .read(key: intro.profileKey)
      .then((v) => v == null ? null : jsonDecode(v) as Map<String, dynamic>);
  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: intro.paper,
    appBar: AppBar(
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      backgroundColor: intro.paper,
      surfaceTintColor: Colors.transparent,
      foregroundColor: intro.ink,
      toolbarHeight: 56,
      leadingWidth: 76,
      leading: Center(
        child: IconButton(
          tooltip: MaterialLocalizations.of(c).backButtonTooltip,
          onPressed: () => Navigator.of(c).maybePop(),
          icon: SvgPicture.asset('assets/onboarding/back.svg', width: 24),
        ),
      ),
      title: const Text(
        '我的拍照方案',
        style: TextStyle(
          color: intro.ink,
          fontSize: 18,
          height: 24 / 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      centerTitle: true,
    ),
    body: FutureBuilder(
      future: profile,
      builder: (c, state) {
        if (state.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final plan = state.data;
        if (plan == null) {
          return Center(
            child: FilledButton(
              onPressed: () => Navigator.of(c).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (ctx) =>
                      intro.Onboarding(onFinished: () => Navigator.pop(ctx)),
                ),
              ),
              child: const Text('生成我的拍照方案'),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(23, 10, 23, 16),
          children: [
            intro.PhotoPlanCard(
              scene: plan['scene'] as String,
              styles: List<String>.from(plan['styles']),
              pains: List<String>.from(plan['focus']),
            ),
          ],
        );
      },
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(23, 8, 23, 20),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff5b1423),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w500,
            ),
            minimumSize: const Size.fromHeight(52),
          ),
          onPressed: () => c.push('/camera/${Pose.formal.first.id}'),
          child: const Text('试试这些姿势'),
        ),
      ),
    ),
  );
}

class ProfileToolsPage extends ConsumerWidget {
  const ProfileToolsPage({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final data = ref.watch(notebookProvider).asData?.value;
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        padding: inset,
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(data?.name ?? '摄影爱好者'),
            subtitle: const Text('本机资料'),
          ),
          entry(
            Icons.favorite_border,
            '我的收藏',
            () => c.push('/browse?filter=${Uri.encodeComponent('收藏')}'),
          ),
          entry(
            Icons.history,
            '最近使用',
            () => c.push('/browse?filter=${Uri.encodeComponent('最近')}'),
          ),
          entry(Icons.accessibility_new, '我的自定义姿势', () => c.push('/custom')),
          entry(Icons.collections_outlined, '我的照片', () => c.push('/photos')),
          entry(Icons.history, 'AI 生成历史', () => c.push('/ai/history')),
          entry(Icons.event_note, '拍摄计划', () => c.push('/plans')),
          if (Platform.isIOS || enableGinMembership)
            entry(
              Icons.card_membership,
              enableGinMembership && !appleSubscriptionsEnabled
                  ? '会员联调'
                  : '会员订阅',
              () => _openMembership(c),
            ),
        ],
      ),
    );
  }
}

class PlansPage extends ConsumerWidget {
  const PlansPage({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final plans = ref.watch(notebookProvider).asData?.value.plans ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('拍摄计划')),
      body: ListView(
        padding: inset,
        children: [
          FilledButton.icon(
            onPressed: () => c.push('/plans/new'),
            icon: const Icon(Icons.add),
            label: const Text('新建拍摄计划'),
          ),
          for (final p in plans)
            ListTile(
              title: Text(p['title'] as String),
              subtitle: Text(p['location'] as String),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => c.push('/plans/${p['id']}'),
            ),
        ],
      ),
    );
  }
}

class NewPlanPage extends ConsumerStatefulWidget {
  const NewPlanPage({super.key, this.initial});
  final String? initial;
  @override
  ConsumerState<NewPlanPage> createState() => _NewPlanPageState();
}

class _NewPlanPageState extends ConsumerState<NewPlanPage> {
  String title = '', location = '';
  late final selected = <String>{if (widget.initial != null) widget.initial!};
  bool saving = false;
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('新建计划')),
    body: ListView(
      padding: inset,
      children: [
        TextField(
          decoration: const InputDecoration(labelText: '主题'),
          onChanged: (s) => setState(() => title = s.trim()),
        ),
        TextField(
          decoration: const InputDecoration(labelText: '地点'),
          onChanged: (s) => location = s.trim(),
        ),
        heading('选择姿势'),
        for (final p in Pose.selectable)
          CheckboxListTile(
            value: selected.contains(p.id),
            onChanged: (v) => setState(() {
              if (v == true) {
                selected.add(p.id);
              } else {
                selected.remove(p.id);
              }
            }),
            title: Text(p.title),
          ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton(
          onPressed: title.isEmpty || selected.isEmpty || saving
              ? null
              : () async {
                  setState(() => saving = true);
                  try {
                    final ordered = selected.toList()
                      ..sort(
                        (a, b) =>
                            Pose.find(a)!.category
                                .compareTo(Pose.find(b)!.category),
                      );
                    final id = await ref
                        .read(notebookProvider.notifier)
                        .plan(title, location, ordered);
                    if (c.mounted) c.replace('/plans/$id');
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: Text('保存计划（${selected.length}）'),
        ),
      ),
    ),
  );
}

class PlanDetail extends ConsumerWidget {
  const PlanDetail(this.id, {super.key});
  final int id;
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final data = ref.watch(notebookProvider).asData?.value;
    final plan = data?.plans.where((r) => r['id'] == id).firstOrNull;
    final rows = data?.items.where((r) => r['plan'] == id) ?? [];
    return Scaffold(
      appBar: AppBar(title: Text(plan?['title'] as String? ?? '拍摄计划')),
      body: ListView(
        padding: inset,
        children: [
          Text(plan?['location'] as String? ?? ''),
          heading('拍摄顺序'),
          for (final row in rows)
            ListTile(
              leading: Icon(
                row['done'] == 1 ? Icons.check_circle : Icons.circle_outlined,
              ),
              title: Text(Pose.find(row['pose'] as String)!.title),
              trailing: const Icon(Icons.camera_alt_outlined),
              onTap: () => openPose(c, Pose.find(row['pose'] as String)!, guide: true, plan: id),
            ),
        ],
      ),
    );
  }
}

class PhotoPage extends ConsumerWidget {
  const PhotoPage({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final photos = ref.watch(notebookProvider).asData?.value.photos ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('我的照片')),
      body: photos.isEmpty
          ? const Center(child: Text('保存的拍摄照片会显示在这里'))
          : GridView.extent(
              maxCrossAxisExtent: 180,
              children: [
                for (final r in photos)
                  InkWell(
                    onTap: () => showDialog(
                      context: c,
                      builder: (ctx) => Dialog(
                        child: Image.file(
                          File(r['path'] as String),
                          errorBuilder: (_, _, _) =>
                              const Text('请在系统相册中查看已保存的照片'),
                        ),
                      ),
                    ),
                    child: Image.file(
                      File(r['path'] as String),
                      fit: BoxFit.cover,
                      cacheWidth: 320,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.photo_outlined),
                    ),
                  ),
              ],
            ),
    );
  }
}
