import 'dart:async';

import 'agreement_link.dart';

import 'package:flutter_svg/flutter_svg.dart';

import 'additional_login.dart';
import '../onboarding.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/network/api_client.dart';
import 'account_service.dart';

bool get mainlandRegion =>
    WidgetsBinding.instance.platformDispatcher.locale.countryCode
        ?.toUpperCase() ==
    'CN';

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.service,
    required this.builder,
    this.showOnboarding = false,
    this.onInteractiveLogin,
  });
  final ValueChanged<AccountSession>? onInteractiveLogin;
  final bool showOnboarding;
  final AccountService service;
  final Widget Function(VoidCallback logout, VoidCallback unauthorized) builder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  late Future<AccountSession?> session;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session = restore();
  }

  bool profileSaved = false;
  Timer? renewal;
  DateTime? renewAt;
  DateTime? lastUnauthorizedRenewal;

  void renew() {
    renewal?.cancel();
    renewAt = null;
    setState(() {
      session = restore();
    });
  }

  void unauthorized(Future<AccountSession?> source) {
    if (!mounted || source != session || loggingOut != null) return;
    final now = DateTime.now();
    final previous = lastUnauthorizedRenewal;
    if (previous != null &&
        now.difference(previous) < const Duration(minutes: 1)) {
      renewal?.cancel();
      renewAt = null;
      lastUnauthorizedRenewal = null;
      setState(() {
        profileSaved = true;
        session = Future.value(null);
      });
      return;
    }
    lastUnauthorizedRenewal = now;
    renew();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final deadline = renewAt;
    if (state == AppLifecycleState.resumed &&
        deadline != null &&
        !DateTime.now().isBefore(deadline)) {
      renew();
    }
  }

  Future<AccountSession?> restore() async {
    final restored = await widget.service.restoreSession();
    return restored == null ? null : verify(restored);
  }

  Future<AccountSession?> verify(AccountSession value) async {
    renewal?.cancel();
    renewAt = null;
    AccountSession? result;
    try {
      result = await widget.service.verifySession(value);
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return null;
      result = await widget.service.verifySession(value);
    }
    final lifetime = widget.service.businessLifetime;
    if (mounted && result != null && lifetime != null) {
      const monthlyInterval = Duration(days: 30);
      final beforeExpiry = lifetime > const Duration(minutes: 1)
          ? lifetime - const Duration(seconds: 30)
          : lifetime;
      final delay = beforeExpiry < monthlyInterval
          ? beforeExpiry
          : monthlyInterval;
      renewAt = DateTime.now().add(delay);
      renewal = Timer(delay, renew);
    }
    return result;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    renewal?.cancel();
    super.dispose();
  }

  Future<void>? loggingOut;
  void logout() {
    loggingOut ??= _logout().whenComplete(() {
      loggingOut = null;
    });
  }

  Future<void> _logout() async {
    try {
      renewAt = null;
      lastUnauthorizedRenewal = null;
      await widget.service.logout();
      renewal?.cancel();
      if (mounted) {
        setState(() {
          session = Future.value(null);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('退出失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AccountSession?>(
    future: session,
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (state.hasData) {
        final source = session;
        return KeyedSubtree(
          key: ObjectKey(source),
          child: widget.builder(logout, () => unauthorized(source)),
        );
      }
      if (widget.showOnboarding && !profileSaved && !state.hasError) {
        return OnboardingLoginFlow(
          service: widget.service,
          onLogin: (value) {
            setState(() {
              widget.onInteractiveLogin?.call(value);
              profileSaved = true;
              session = verify(value);
            });
          },
        );
      }
      return _LoginPage(
        service: widget.service,
        phoneRegion: mainlandRegion,
        onLogin: (value) => setState(() {
          widget.onInteractiveLogin?.call(value);
          session = verify(value);
        }),
      );
    },
  );
}

class OnboardingLoginFlow extends StatefulWidget {
  const OnboardingLoginFlow({
    super.key,
    required this.service,
    required this.onLogin,
    this.previewPlan = false,
  });
  final AccountService service;
  final ValueChanged<AccountSession> onLogin;
  final bool previewPlan;
  @override
  State<OnboardingLoginFlow> createState() => _OnboardingLoginFlowState();
}

class _OnboardingLoginFlowState extends State<OnboardingLoginFlow> {
  bool login = false;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Offstage(
        offstage: login,
        child: Onboarding(
          previewPlan: widget.previewPlan,
          onFinished: () => setState(() => login = true),
        ),
      ),
      if (login)
        _LoginPage(
          service: widget.service,
          phoneRegion: mainlandRegion,
          onLogin: widget.onLogin,
          onBack: () => setState(() => login = false),
        ),
    ],
  );
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({
    required this.service,
    required this.phoneRegion,
    this.onBack,
    required this.onLogin,
  });
  final AccountService service;
  final bool phoneRegion;
  final VoidCallback? onBack;
  final ValueChanged<AccountSession> onLogin;
  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  bool emailLogin = false;
  final email = TextEditingController();
  final password = TextEditingController();
  bool get showPhone => widget.phoneRegion;
  bool agreed = false;
  bool prompting = false;
  bool phoneInvalid = false, codeInvalid = false;
  String get phoneDigits => phone.text.replaceAll(' ', '');
  String get codeDigits => code.text.replaceAll(' ', '');
  final phone = TextEditingController();
  final code = TextEditingController();
  final cancel = CancelToken();
  Timer? timer;
  bool busy = false;
  String? feedback;
  String get number => '86-$phoneDigits';
  bool get validPhone => RegExp(r'^1[3-9][0-9]{9}$').hasMatch(phoneDigits);
  int get seconds => widget.service.resendSeconds(number);

  @override
  void initState() {
    super.initState();
    if (widget.phoneRegion) {
      unawaited(widget.service.preparePhoneLoginConnection());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    cancel.cancel();
    email.dispose();
    password.dispose();
    phone.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> submit({bool sendCode = false, LoginMethod? method}) async {
    if (busy || prompting) return;
    try {
      if (!sendCode && !agreed) {
        prompting = true;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            backgroundColor: paper,
            title: const Text('用户协议与隐私政策', style: TextStyle(color: ink)),
            content: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('登录前，请阅读并同意'),
                link('《用户协议》', loginTermsUrl),
                const Text('和'),
                link('《隐私政策》', loginPrivacyUrl),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: ink),
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('同意并继续'),
              ),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        setState(() => agreed = true);
      }
      if (!sendCode &&
          method == null &&
          showPhone &&
          (!validPhone || codeDigits.length != 6)) {
        setState(() {
          phoneInvalid = !validPhone;
          codeInvalid = validPhone;
          feedback = null;
        });
        return;
      }
      setState(() {
        busy = true;
        feedback = null;
      });
      var consent = false;
      if (method == LoginMethod.fusion) {
        const terms = loginTermsUrl;
        const privacy = loginPrivacyUrl;
        if (terms.isEmpty || privacy.isEmpty) {
          throw StateError('请先配置服务协议和隐私政策地址');
        }
        consent =
            await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('本机号码一键登录'),
                content: const SelectableText(
                  '使用本机号码登录需要通过运营商验证。\n服务协议：$terms\n隐私政策：$privacy',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      minimumSize: const Size.fromHeight(56),
                    ),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('同意并继续'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!consent || !mounted) return;
      }
      if (sendCode) {
        await widget.service.sendPhoneVerify(
          phone: number,
          cancelToken: cancel,
        );
        feedback = null;
      } else {
        final value = method != null
            ? await widget.service.additionalLogin(
                method,
                email: method == LoginMethod.email ? email.text.trim() : '',
                password: method == LoginMethod.email ? password.text : '',
                fusionConsent: consent,
                cancelToken: cancel,
              )
            : showPhone
            ? await widget.service.phoneVerifyLogin(
                phone: number,
                code: codeDigits,
                cancelToken: cancel,
              )
            : await widget.service.googleLogin(cancelToken: cancel);
        if (mounted) widget.onLogin(value);
      }
    } on PhoneFallback {
      feedback = '请使用手机号和验证码登录';
    } catch (error) {
      feedback = switch (error) {
        GoogleLoginException e => e.cancelled ? null : e.message,
        SignInWithAppleAuthorizationException e =>
          e.code == AuthorizationErrorCode.canceled
              ? null
              : 'Apple 授权未完成（${e.code.name}）',
        SignInWithAppleNotSupportedException() => '当前设备不支持 Apple 登录',
        SignInWithAppleException() => '未能获取 Apple 登录凭证',
        ApiDecodeException e => e.message,
        AccountException e => e.message,
        DioException e => e.userMessage,
        StateError e => e.message,
        _ => '请求失败，请重试',
      };
      if (showPhone &&
          method == null &&
          !sendCode &&
          error is AccountException &&
          error.operation == AccountOperation.login &&
          error.status == 3) {
        codeInvalid = true;
        final digits = codeDigits;
        code.value = TextEditingValue(
          text: digits,
          selection: TextSelection.collapsed(offset: digits.length),
        );
        feedback = null;
      }
    } finally {
      prompting = false;
      if (mounted) {
        setState(() => busy = false);
        if (sendCode && seconds > 0) {
          timer?.cancel();
          final lastSentNumber = number;
          timer = Timer.periodic(const Duration(seconds: 1), (t) {
            setState(() {});
            if (widget.service.resendSeconds(lastSentNumber) == 0) t.cancel();
          });
        }
      }
    }
  }

  Future<void> openAgreement(String url) async {
    if (await launchAgreement(url)) return;
    if (mounted) setState(() => feedback = '无法打开链接，请稍后重试');
  }

  Widget link(String title, String url) => Semantics(
    link: true,
    child: InkWell(
      onTap: () => openAgreement(url),
      child: Text(
        title,
        style: const TextStyle(decoration: TextDecoration.underline),
      ),
    ),
  );
  Widget agreementRow() {
    return DefaultTextStyle(
      style: const TextStyle(fontSize: 12, height: 1.5, color: ink),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            checked: agreed,
            button: true,
            child: InkWell(
              onTap: busy ? null : () => setState(() => agreed = !agreed),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(left: 4, right: 6),
                    decoration: BoxDecoration(
                      color: agreed ? ink : paper,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: ink),
                    ),
                    child: agreed
                        ? const Icon(Icons.check, size: 11, color: paper)
                        : null,
                  ),
                  const Text('我已阅读并同意'),
                ],
              ),
            ),
          ),
          link('《用户协议》', loginTermsUrl),
          const Text('和'),
          link('《隐私政策》', loginPrivacyUrl),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget primaryLoginButton(String label) => FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: ink,
        foregroundColor: paper,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      onPressed: busy
          ? null
          : () => submit(method: emailLogin ? LoginMethod.email : null),
      child: Text(label),
    );
    const red = Color(0xffd84242);
    const fieldStyle = TextStyle(fontSize: 16, color: ink);
    Widget field(Widget child, {String? error, double height = 56}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: blush,
            borderRadius: BorderRadius.circular(12),
            border: error == null ? null : Border.all(color: red),
          ),
          child: child,
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: red),
              ),
            ),
          ),
      ],
    );
    InputDecoration hint(String value) => InputDecoration(
      hintText: value,
      hintStyle: const TextStyle(color: Color(0xff79696c), fontSize: 14),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      isCollapsed: true,
    );
    return Scaffold(
      backgroundColor: paper,
      body: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: .05,
              child: Image.asset(
                'assets/onboarding/imgFabric.png',
                fit: BoxFit.cover,
              ),
            ),
          ),
          Positioned.fill(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                23,
                MediaQuery.paddingOf(context).top.clamp(52, 100).toDouble(),
                23,
                32,
              ),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onBack == null)
                      const SizedBox(height: 44)
                    else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 40,
                          height: 44,
                          child: IconButton(
                            tooltip: '返回',
                            onPressed: busy ? null : widget.onBack,
                            icon: SvgPicture.asset(
                              'assets/onboarding/back.svg',
                              width: 24,
                              height: 24,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 26),
                    const Text(
                      '下次打开\n继续你的拍摄',
                      style: TextStyle(
                        color: ink,
                        fontSize: 32,
                        height: 42 / 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '登录以保存方案和同步记录',
                      style: TextStyle(
                        color: Color(0xff79696c),
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 60),
                    if (emailLogin) ...[
                      field(
                        TextField(
                          controller: email,
                          enabled: !busy,
                          style: fieldStyle,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          decoration: hint('输入邮箱'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      field(
                        TextField(
                          controller: password,
                          enabled: !busy,
                          style: fieldStyle,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          autocorrect: false,
                          enableSuggestions: false,
                          onSubmitted: (_) => submit(method: LoginMethod.email),
                          decoration: hint('输入密码'),
                        ),
                      ),
                      const SizedBox(height: 30),
                    ] else if (showPhone) ...[
                      field(
                        Row(
                          children: [
                            Text('+86', style: fieldStyle),
                            const SizedBox(width: 10),
                            Container(
                              width: 1,
                              height: 16,
                              color: ink.withValues(alpha: .4),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: phone,
                                enabled: !busy,
                                style: fieldStyle.copyWith(
                                  color: phoneInvalid ? red : ink,
                                ),
                                keyboardType: TextInputType.phone,
                                autofillHints: const [
                                  AutofillHints.telephoneNumberNational,
                                ],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  _GroupedDigits.phone,
                                ],
                                decoration: hint('输入手机号'),
                                onChanged: (_) => setState(() {
                                  feedback = null;
                                  phoneInvalid =
                                      phoneDigits.length >= 11 && !validPhone;
                                  codeInvalid = false;
                                  code.clear();
                                }),
                              ),
                            ),
                          ],
                        ),
                        height: 54,
                        error: phoneInvalid ? "请输入有效的手机号" : null,
                      ),
                      const SizedBox(height: 16),
                      field(
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: code,
                                enabled: !busy,
                                style: fieldStyle.copyWith(
                                  color: codeInvalid ? red : ink,
                                ),
                                onChanged: (_) {
                                  setState(() {
                                    codeInvalid = false;
                                    feedback = null;
                                  });
                                },
                                keyboardType: TextInputType.number,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(6),
                                  _GroupedDigits.code,
                                ],
                                decoration: hint('请输入验证码'),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: ink,
                                disabledForegroundColor: const Color(
                                  0xff79696c,
                                ),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: busy || seconds > 0
                                  ? null
                                  : () {
                                      if (validPhone) {
                                        submit(sendCode: true);
                                      } else {
                                        setState(() {
                                          phoneInvalid = true;
                                          feedback = null;
                                        });
                                      }
                                    },
                              child: Text(
                                seconds > 0 ? '$seconds 秒后重试' : '获取验证码',
                              ),
                            ),
                          ],
                        ),
                        error: codeInvalid ? "验证码有误，请重试" : null,
                      ),
                      const SizedBox(height: 30),
                    ],
                    agreementRow(),
                    const SizedBox(height: 30),
                    primaryLoginButton(
                      emailLogin
                          ? '使用邮箱登录'
                          : showPhone
                          ? '使用手机号登录'
                          : 'Sign in with Google',
                    ),
                    ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          foregroundColor: ink,
                          side: const BorderSide(color: ink),
                        ),
                        onPressed: busy
                            ? null
                            : () => submit(method: LoginMethod.apple),
                        icon: SvgPicture.asset(
                          'assets/onboarding/apple.svg',
                          width: 28,
                          height: 28,
                        ),
                        label: const Text(
                          '通过 Apple 继续',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              emailLogin = !emailLogin;
                              password.clear();
                              feedback = null;
                            }),
                      child: Text(
                        emailLogin
                            ? (showPhone ? '切换到手机号登录' : '切换到 Google 登录')
                            : '邮箱登录',
                      ),
                    ),
                    if (busy) const LinearProgressIndicator(),
                    if (feedback != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(feedback!, style: fieldStyle),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupedDigits extends TextInputFormatter {
  const _GroupedDigits(this.length, this.breaks);
  static const phone = _GroupedDigits(11, [3, 7]);
  static const code = _GroupedDigits(6, [3]);
  final int length;
  final List<int> breaks;
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text;
    if (digits.length != length ||
        (length == 11 && !RegExp(r'^1[3-9]').hasMatch(digits))) {
      return newValue;
    }
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (breaks.contains(i)) buffer.write(' ');
      buffer.write(digits[i]);
    }
    int offset(int pos) =>
        pos < 0 ? buffer.length : pos + breaks.where((i) => i <= pos).length;
    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection(
        baseOffset: offset(newValue.selection.baseOffset),
        extentOffset: offset(newValue.selection.extentOffset),
      ),
    );
  }
}
