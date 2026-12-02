import 'dart:async';

import 'package:flutter/foundation.dart';

import 'additional_login.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/network/api_client.dart';
import 'account_service.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.service, required this.builder});
  final AccountService service;
  final Widget Function(VoidCallback logout) builder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Future<AccountSession?> session;
  late final phoneRegion =
      WidgetsBinding.instance.platformDispatcher.locale.countryCode
          ?.toUpperCase() ==
      'CN';

  @override
  void initState() {
    super.initState();
    session = widget.service.restoreSession();
  }

  Future<void>? loggingOut;
  void logout() {
    loggingOut ??= _logout().whenComplete(() {
      loggingOut = null;
    });
  }

  Future<void> _logout() async {
    try {
      await widget.service.logout();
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
      if (state.hasError) {
        return Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => setState(() {
                session = widget.service.restoreSession();
              }),
              child: const Text('无法读取登录状态，点击重试'),
            ),
          ),
        );
      }
      if (state.hasData) return widget.builder(logout);
      return _LoginPage(
        service: widget.service,
        phoneRegion: phoneRegion,
        onLogin: (value) => setState(() {
          session = Future.value(value);
        }),
      );
    },
  );
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({
    required this.service,
    required this.phoneRegion,
    required this.onLogin,
  });
  final AccountService service;
  final bool phoneRegion;
  final ValueChanged<AccountSession> onLogin;
  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  bool? phoneOverride;
  bool get showPhone => phoneOverride ?? widget.phoneRegion;
  bool emailMode = false;
  final email = TextEditingController();
  final password = TextEditingController();
  final phone = TextEditingController();
  final code = TextEditingController();
  final cancel = CancelToken();
  Timer? timer;
  bool busy = false;
  String? feedback;
  String get number => '86-${phone.text}';
  bool get validPhone => RegExp(r'^1[0-9]{10}$').hasMatch(phone.text);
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
    if (busy) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      var consent = false;
      if (method == LoginMethod.fusion) {
        const terms = String.fromEnvironment('TERMS_URL');
        const privacy = String.fromEnvironment('PRIVACY_URL');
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
        feedback = '验证码已发送';
      } else {
        final value = method != null
            ? await widget.service.additionalLogin(
                method,
                email: email.text,
                password: password.text,
                fusionConsent: consent,
                cancelToken: cancel,
              )
            : showPhone
            ? await widget.service.phoneVerifyLogin(
                phone: number,
                code: code.text,
                cancelToken: cancel,
              )
            : await widget.service.googleLogin(cancelToken: cancel);
        if (mounted) widget.onLogin(value);
      }
    } on PhoneFallback {
      phoneOverride = true;
      emailMode = false;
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
    } finally {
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

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'ViiTorCam',
                    style: Theme.of(context).textTheme.displayMedium,
                  ),
                  const SizedBox(height: 24),
                  if (emailMode) ...[
                    TextField(
                      controller: email,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: "邮箱"),
                    ),
                    TextField(
                      controller: password,
                      enabled: !busy,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: "密码"),
                    ),
                  ] else if (showPhone) ...[
                    TextField(
                      controller: phone,
                      enabled: !busy,
                      keyboardType: TextInputType.phone,
                      autofillHints: const [
                        AutofillHints.telephoneNumberNational,
                      ],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                      onChanged: (_) => setState(() {
                        feedback = null;
                        code.clear();
                      }),
                      decoration: const InputDecoration(
                        labelText: '手机号',
                        prefixText: '+86 ',
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: code,
                            enabled: !busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            autofillHints: const [AutofillHints.oneTimeCode],
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(labelText: '验证码'),
                          ),
                        ),
                        TextButton(
                          onPressed: busy || !validPhone || seconds > 0
                              ? null
                              : () => submit(sendCode: true),
                          child: Text(
                            seconds > 0 ? '${seconds}s 后重发' : '获取验证码',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
                  FilledButton(
                    onPressed:
                        busy ||
                            (!emailMode &&
                                showPhone &&
                                (!validPhone || code.text.isEmpty))
                        ? null
                        : () => submit(
                            method: emailMode ? LoginMethod.email : null,
                          ),
                    child: Text(
                      emailMode || showPhone ? '登录' : 'Sign in with Google',
                    ),
                  ),
                  ExpansionTile(
                    title: const Text('其他登录方式'),
                    children: [
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                phoneOverride = !showPhone;
                                emailMode = false;
                                feedback = null;
                              }),
                        child: Text(showPhone ? '使用 Google 登录' : '使用手机验证码'),
                      ),
                      for (final method in LoginMethod.values)
                        if ((method != LoginMethod.apple &&
                                    method != LoginMethod.alipay ||
                                defaultTargetPlatform == TargetPlatform.iOS) &&
                            (method != LoginMethod.facebook ||
                                defaultTargetPlatform == TargetPlatform.iOS ||
                                defaultTargetPlatform ==
                                    TargetPlatform.android))
                          TextButton(
                            onPressed: busy
                                ? null
                                : () {
                                    if (method == LoginMethod.email) {
                                      setState(() {
                                        emailMode = true;
                                        feedback = null;
                                      });
                                    } else {
                                      submit(method: method);
                                    }
                                  },
                            child: Text(method.label),
                          ),
                    ],
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (feedback != null)
                    Semantics(liveRegion: true, child: Text(feedback!)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
