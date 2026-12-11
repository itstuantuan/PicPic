import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth/account_service.dart';
import 'auth/agreement_link.dart';
import 'confirmation_dialog.dart';

class WelcomeNoticeGate extends StatefulWidget {
  const WelcomeNoticeGate({
    super.key,
    required this.child,
    required this.onReady,
  });

  final Widget child;
  final Future<void> Function() onReady;

  @override
  State<WelcomeNoticeGate> createState() => _WelcomeNoticeGateState();
}

class _WelcomeNoticeGateState extends State<WelcomeNoticeGate> {
  static const seenKey = 'welcome_notice_seen';
  bool ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => start());
  }

  Future<void> start() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } on Exception {
      // Show the notice if the stored preference cannot be read.
    }
    if (!mounted) return;
    if (prefs?.getBool(seenKey) != true) {
      final read = await showConfirmationDialog(
        context,
        title: '欢迎使用 ViiTor Cam',
        scrollableBody: const _NoticeText(),
        cancelLabel: null,
        confirmLabel: '我知道了',
      );
      if (!mounted || read != true) return;
      try {
        await prefs?.setBool(seenKey, true);
      } on Exception {
        // A storage failure must not prevent entering the app.
      }
      if (!mounted) return;
      try {
        await const OptionalMethodChannel('viitorcam/settings')
            .invokeMethod<void>('requestInitialCameraPermission');
      } on PlatformException {
        // Camera access can still be requested from the viewfinder.
      }
    }
    if (!mounted) return;
    await widget.onReady();
    if (mounted) setState(() => ready = true);
  }

  @override
  Widget build(BuildContext context) => ready ? widget.child : const Scaffold();
}

class _NoticeText extends StatefulWidget {
  const _NoticeText();

  @override
  State<_NoticeText> createState() => _NoticeTextState();
}

class _NoticeTextState extends State<_NoticeText> {
  late final privacy = TapGestureRecognizer()
    ..onTap = () => open(loginPrivacyUrl);
  late final terms = TapGestureRecognizer()..onTap = () => open(loginTermsUrl);

  Future<void> open(String url) async {
    if (!await launchAgreement(url) && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开链接，请稍后重试')));
    }
  }

  @override
  void dispose() {
    privacy.dispose();
    terms.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontWeight: FontWeight.w700);
    const link = TextStyle(decoration: TextDecoration.underline);
    final privacyLink = TextSpan(
      text: '《隐私政策》',
      style: link,
      recognizer: privacy,
    );
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'ViiTor Cam 由北京云上曲率科技有限公司提供。使用前，请阅读'),
          privacyLink,
          const TextSpan(text: '和'),
          TextSpan(text: '《用户协议》', style: link, recognizer: terms),
          const TextSpan(text: '，了解我们如何处理和保护你的个人信息。'),
          const TextSpan(text: '\n\n账号与服务\n', style: heading),
          const TextSpan(text: '我们会处理你注册或登录时提供的账号，用于创建账号、验证身份和提供账号服务。'),
          const TextSpan(text: '\n\n应用运行与反馈\n', style: heading),
          const TextSpan(
            text: '我们会收集必要的账号信息，用于注册登录、身份验证及账号管理；收集设备和应用信息，用于设备适配、兼容性检查及故障排查，保障应用稳定运行。',
          ),
          const TextSpan(text: '\n\n相机与照片\n', style: heading),
          const TextSpan(
            text: '首次使用时，我们将申请相机权限，用于实时取景和拍照；保存照片时，将按需申请相册写入权限。姿势识别在你的设备本地完成，拍摄照片保存到你的手机相册。',
          ),
          const TextSpan(text: '\n\n管理个人信息\n', style: heading),
          const TextSpan(
            text: '你可以通过设置入口管理账号、申请删除个人信息或注销账号，也可以在手机系统设置中管理相关权限。详情请查看',
          ),
          privacyLink,
          const TextSpan(text: '。'),
        ],
      ),
      style: const TextStyle(
        color: Color(0xff5b1423),
        fontSize: 15,
        height: 1.5,
      ),
    );
  }
}
