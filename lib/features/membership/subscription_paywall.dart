part of 'apple_subscriptions.dart';

const _paper = Color(0xfffdf6ef);
const _wine = Color(0xff710014);
const _coral = Color(0xffd64c4c);
const _asset = 'assets/onboarding/paywall-';

String? _period(ProductDetails product) {
  if (product is! AppStoreProduct2Details) return null;
  final period = product.sk2Product.subscription?.subscriptionPeriod;
  if (period == null || period.value != 1) return null;
  return switch (period.unit) {
    SK2SubscriptionPeriodUnit.year => '年',
    SK2SubscriptionPeriodUnit.month => '月',
    SK2SubscriptionPeriodUnit.week => '周',
    SK2SubscriptionPeriodUnit.day => '天',
  };
}

class _SubscriptionPaywall extends StatefulWidget {
  const _SubscriptionPaywall({
    super.key,
    required this.sub,
    required this.sales,
    required this.intro,
    this.example,
  });
  final bool sales, intro;
  final String? example;
  final AppleSubscriptions sub;
  @override
  State<_SubscriptionPaywall> createState() => _SubscriptionPaywallState();
}

class _SubscriptionPaywallState extends State<_SubscriptionPaywall>
    with WidgetsBindingObserver {
  String? selectedId;
  bool restoring = false;
  bool launching = false;
  int statusReads = 0;

  Future<void> purchase(ProductDetails product) async {
    if (launching) return;
    setState(() => launching = true);
    try {
      await widget.sub.start(product);
    } finally {
      if (mounted && launching) setState(() => launching = false);
    }
  }

  Future<void> readStatus() async {
    setState(() => statusReads++);
    try {
      await widget.sub.readMembershipOnEntry();
    } finally {
      if (mounted) setState(() => statusReads--);
    }
  }

  String? toast;
  Timer? toastTimer;

  void showToast(String text) {
    toastTimer?.cancel();
    setState(() => toast = text);
    toastTimer = Timer(
      const Duration(seconds: 2),
      () => setState(() => toast = null),
    );
  }

  Future<void> restore() async {
    if (restoring) return;
    toastTimer?.cancel();
    setState(() {
      restoring = true;
      toast = null;
    });
    final delay = Future<void>.delayed(const Duration(seconds: 2));
    final result = await widget.sub.start();
    await delay;
    if (!mounted) return;
    setState(() => restoring = false);
    if (ModalRoute.of(context)?.isCurrent == true && result != null) {
      showToast(result);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.sales) unawaited(readStatus());
  }

  @override
  void dispose() {
    toastTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && launching) {
      setState(() => launching = false);
    }
    if (state == AppLifecycleState.resumed) unawaited(readStatus());
  }

  Future<void> refresh() async {
    await Future.wait([
      readStatus(),
      widget.sub.refresh(checkUnfinished: true),
    ]);
  }

  Future<void> agreement(String url) async {
    if (!await launchAgreement(url) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(subscriptionText('无法打开链接，请稍后重试'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = widget.sub;
    final active = sub.membershipActive == true;
    final known = storeOnly || sub.membershipActive != null;
    final busy = restoring || sub.purchasing || sub.loading;
    final offers =
        sub.products
            .where((p) => known && (!active || sub.isUpgrade(p.id)))
            .toList()
          ..sort(
            (a, b) =>
                (sub.tierOf(a.id) ?? 999).compareTo(sub.tierOf(b.id) ?? 999),
          );
    final selected =
        offers.where((p) => p.id == selectedId).firstOrNull ??
        offers.where((p) => _period(p) == '年').firstOrNull ??
        offers.firstOrNull;
    final period = selected == null ? null : _period(selected);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final footerHeight = 128.0 + bottomInset;
    final headerColor = widget.sales ? Colors.black : _wine;
    final headerBackground = widget.sales ? Colors.transparent : _paper;
    final page = Scaffold(
      backgroundColor: headerBackground,
      appBar: AppBar(
        backgroundColor: headerBackground,
        foregroundColor: headerColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 49,
        centerTitle: true,
        leadingWidth: 76,
        leading: IconButton(
          tooltip: widget.intro
              ? subscriptionText('关闭')
              : subscriptionText('返回'),
          onPressed: () => Navigator.maybePop(context),
          icon: widget.intro
              ? const Icon(Icons.close)
              : SvgPicture.asset(
                  '${_asset}back.svg',
                  width: 24,
                  height: 24,
                  colorFilter: widget.sales
                      ? const ColorFilter.mode(Colors.black, BlendMode.srcIn)
                      : null,
                ),
        ),
        title: Text(
          widget.sales ? 'ViiTorCam Plus' : subscriptionText('会员权益与管理'),
          style: TextStyle(
            color: headerColor,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 23),
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: widget.sales ? const Color(0xff463e39) : _wine,
                disabledForegroundColor: restoring ? headerColor : null,
                textStyle: TextStyle(
                  fontSize: 14,
                  fontWeight: widget.sales ? FontWeight.w500 : FontWeight.w600,
                ),
                minimumSize: const Size(0, 44),
                padding: EdgeInsets.zero,
              ),
              onPressed: busy ? null : restore,
              child: restoring
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: headerColor,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text(subscriptionText('恢复中')),
                      ],
                    )
                  : Text(subscriptionText('恢复购买')),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: RefreshIndicator(
                onRefresh: refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    23,
                    16,
                    23,
                    selected == null ? bottomInset + 16 : footerHeight,
                  ),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (widget.sales)
                      _SalesHero(example: widget.example)
                    else
                      Semantics(
                        label: active ? _activePlanLabel(sub) : null,
                        child: GestureDetector(
                          onLongPress: kDebugMode
                              ? () => showModalBottomSheet<void>(
                                  context: context,
                                  builder: (sheet) => SafeArea(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ListTile(
                                          title: Text(
                                            subscriptionText('清除本地交易记录'),
                                          ),
                                          onTap: () {
                                            Navigator.pop(sheet);
                                            sub.clearLocalPurchases();
                                          },
                                        ),
                                        ListTile(
                                          title: Text(
                                            subscriptionText('结束未完成的苹果交易'),
                                          ),
                                          onTap: () {
                                            Navigator.pop(sheet);
                                            sub.discardUnfinishedTransactions();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : null,
                          child: _MembershipHero(
                            active: active,
                            status: active
                                ? (sub.grantEnd == null
                                      ? subscriptionText('会员有效')
                                      : subscriptionText(
                                          '会员有效 · 有效期至@',
                                          _day(sub.grantEnd!)
                                              .replaceAll('-', '/'),
                                        ))
                                : known
                                ? subscriptionText('解锁完整姿势、拍摄引导与会员滤镜')
                                : subscriptionText('正在核对会员状态'),
                          ),
                        ),
                      ),
                    if (!restoring && sub.message.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: SelectableText(sub.message),
                        ),
                      ),
                    if (!busy && (!known || (!active && offers.isEmpty)))
                      TextButton(
                        onPressed: refresh,
                        child: Text(
                          !known
                              ? subscriptionText('重新核对会员状态')
                              : subscriptionText('暂无可售订阅 · 刷新'),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.only(top: widget.sales ? 36 : 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final p in offers) ...[
                            _PlanCard(
                              product: p,
                              selected: p.id == selected?.id,
                              onTap: busy || !sub.canBuy(p.id)
                                  ? null
                                  : () => setState(() => selectedId = p.id),
                            ),
                            const SizedBox(height: 18),
                          ],
                          _BenefitsTable(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (selected != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    23,
                    33,
                    23,
                    bottomInset > 2 ? bottomInset - 2 : 0,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00faf3eb), Color(0xfffaf3eb)],
                      stops: [0, 0.202],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        subscriptionText('自动续订，可在商店订阅管理中取消'),
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: _coral,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 56,
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            disabledBackgroundColor: launching ? _coral : null,
                            disabledForegroundColor: launching ? _paper : null,
                            backgroundColor: _coral,
                            foregroundColor: _paper,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: busy || !sub.canBuy(selected.id)
                              ? null
                              : () => purchase(selected),
                          child: Text(
                            active
                                ? (period == null
                                      ? subscriptionText('升级到@', selected.title)
                                      : subscriptionText(
                                          '升级到@',
                                          subscriptionText('连续包$period'),
                                        ))
                                : subscriptionText('开启我的 PLUS 体验'),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      DefaultTextStyle.merge(
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                          height: 1.25,
                          color: _coral,
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            Text("${subscriptionText('订阅即同意')} "),
                            for (final link in [
                              ('服务条款', loginTermsUrl),
                              ('隐私政策', loginPrivacyUrl),
                            ]) ...[
                              if (link.$1 == '隐私政策') const Text(' · '),
                              Semantics(
                                link: true,
                                child: GestureDetector(
                                  onTap: () => agreement(link.$2),
                                  child: Text(
                                    subscriptionText(link.$1),
                                    style: const TextStyle(
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (toast != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Semantics(
                        liveRegion: true,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xe6333031),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            child: Text(
                              subscriptionText(toast!),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                                color: Colors.white,
                                fontSize: 14,
                              ),
                            ),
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
    );
    final waiting = launching || restoring || sub.loading || statusReads > 0;
    return PopScope(
      canPop: !waiting,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.sales)
            ColoredBox(
              color: _paper,
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: .10,
                  child: Image.asset(
                    'assets/onboarding/imgFabric.png',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          page,
          if (waiting) ...[
            const ModalBarrier(dismissible: false, color: Color(0x44000000)),
            Center(
              child: CircularProgressIndicator(
                color: Colors.white,
                semanticsLabel: launching
                    ? subscriptionText('正在打开 App Store')
                    : restoring
                    ? subscriptionText('恢复中')
                    : subscriptionText('正在读取订阅'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SalesHero extends StatelessWidget {
  const _SalesHero({this.example});
  final String? example;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 366 / 263,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('${_asset}poses.png', fit: BoxFit.fill),
            if (example != null)
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: .635,
                  heightFactor: 1,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: _paper,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _coral, width: 2),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _coral, width: 2),
                    ),
                    child: Image.asset(example!, fit: BoxFit.cover),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 15),
      const Text(
        'VIITOR MEMBERSHIP',
        style: TextStyle(color: _coral, fontSize: 11, letterSpacing: 3),
      ),
      const SizedBox(height: 6),
      Text(
        subscriptionText('好姿势 · 好氛围\n拍出喜欢的自己'),
        style: TextStyle(
          color: _coral,
          fontSize: 25,
          height: 1.50,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _MembershipHero extends StatelessWidget {
  const _MembershipHero({required this.active, required this.status});
  final bool active;
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: _wine,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Stack(
      children: [
        Positioned.fill(
          child: Opacity(
            opacity: 0.47,
            child: Image.asset('${_asset}wine.jpg', fit: BoxFit.cover),
          ),
        ),
        Positioned(
          right: 20,
          top: 19,
          child: Image.asset('${_asset}mark.png', width: 93, height: 77),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 156),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 80, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  active
                      ? 'ViiTorCam Plus'
                      : subscriptionText('开通 ViiTorCam Plus'),
                  style: const TextStyle(
                    color: Color(0xffe6cba4),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  status,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    color: Color(0xffe6cba4),
                    height: 16 / 12,
                    letterSpacing: 0.24,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

// Keep the store's currency prefix/suffix (for example US$ versus $).
// Only substitute the amount when the store's number format is recognized.
String? _monthlyEquivalent(ProductDetails product) {
  final digits = RegExp(r'[0-9](?:[0-9.,\s]*[0-9])?').firstMatch(product.price);
  if (digits == null) return null;
  final original = digits.group(0);
  for (final locale in ['en_US', 'de_DE', 'fr_FR']) {
    final format = NumberFormat.currency(
      locale: locale,
      name: product.currencyCode,
      symbol: '',
    );
    final localAmount = format.format(product.rawPrice).trim();
    final wholeAmount = NumberFormat.decimalPattern(locale)
        .format(product.rawPrice);
    if (original == localAmount || original == wholeAmount) {
      return product.price.replaceRange(
        digits.start,
        digits.end,
        format.format(product.rawPrice / 12).trim(),
      );
    }
  }
  return null;
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.product,
    required this.selected,
    required this.onTap,
  });
  final ProductDetails product;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final period = _period(product);
    final annual = period == '年';
    final equivalent = annual ? _monthlyEquivalent(product) : null;
    final amount = equivalent ?? product.price;
    const small = TextStyle(
      fontWeight: FontWeight.w500,
      color: Color(0xccd64c4c),
      fontSize: 12,
      height: 16 / 12,
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            constraints: BoxConstraints(minHeight: annual ? 80 : 70),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xfff4e9e2),
                  Color(0xfffffaf5),
                  Color(0xfffaf5ef),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? const Color(0xffc44747) : Colors.white,
                width: selected ? 2 : 1,
              ),
              boxShadow: selected
                  ? const [
                      BoxShadow(color: Color(0x66c44747), blurRadius: 15),
                      BoxShadow(color: Color(0x1ad64c4c), blurRadius: 10),
                    ]
                  : null,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: onTap,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    selected ? 18 : 19,
                    12,
                    selected ? 16 : 17,
                    12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              period == null
                                  ? product.title
                                  : subscriptionText('连续包$period'),
                              style: const TextStyle(
                                color: _coral,
                                fontSize: 16,
                                height: 22 / 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (annual) ...[
                              const SizedBox(height: 8),
                              Text(
                                "${product.price}/${subscriptionText('年')}",
                                style: small,
                              ),
                            ],
                          ],
                        ),
                      ),
                      Flexible(
                        fit: FlexFit.tight,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                amount,
                                style: const TextStyle(
                                  color: _coral,
                                  fontSize: 20,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (period != null) ...[
                              SizedBox(height: annual ? 6 : 4),
                              Text(
                                equivalent != null
                                    ? subscriptionText('折合每月')
                                    : "/${subscriptionText(period)}",
                                style: small,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      SvgPicture.asset(
                        '$_asset${selected ? 'selected' : 'unselected'}.svg',
                        width: 24,
                        height: 24,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (annual)
            Positioned(
              top: -12,
              left: 13,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: _coral,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    subscriptionText('最多人买'),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      height: 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BenefitsTable extends StatelessWidget {
  const _BenefitsTable();
  static const names = ['姿势拍摄', '全部姿势引导', '全部滤镜使用', '全部内容拍摄保存'];
  @override
  Widget build(BuildContext context) {
    const font = TextStyle(
      color: Color(0xff313136),
      fontSize: 12,
      height: 16 / 12,
    );
    Widget label(String text, {bool bold = false}) => Text(
      subscriptionText(text),
      style: font.copyWith(
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      ),
    );
    return Container(
      height: 195,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0x80ffffff),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Positioned(top: 19, left: 15, child: label('权益', bold: true)),
          for (final (index, name) in names.indexed)
            Positioned(
              top: 50 + index * 35.5,
              left: 15,
              right: 158,
              child: label(name),
            ),
          Positioned(
            top: 19,
            right: 112,
            child: SizedBox(
              width: 44,
              child: Center(child: label('免费', bold: true)),
            ),
          ),
          for (var i = 0; i < names.length; i++)
            Positioned(
              top: 49 + i * 35.5,
              right: 125,
              child: Icon(
                i == 0 ? Icons.check : Icons.remove,
                color: i == 0 ? _coral : Colors.grey,
                size: 18,
              ),
            ),
          Positioned(
            top: 10,
            right: 10,
            bottom: 10,
            width: 80,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x1ad64c4c),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: 7,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SvgPicture.asset(
                          '${_asset}plus.svg',
                          width: 50,
                          height: 20,
                        ),
                        const Text(
                          'PLUS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            height: 1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < names.length; i++)
                    Positioned(
                      top: 39 + i * 35.5,
                      child: const Icon(Icons.check, color: _coral, size: 18),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
