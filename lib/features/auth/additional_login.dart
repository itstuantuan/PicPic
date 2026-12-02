import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:fluwx/fluwx.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

enum LoginMethod {
  email('邮箱密码', 'email_login'),
  apple('Apple', 'apple_login'),
  wechat('微信', 'wechat_login'),
  alipay('支付宝', 'alipay_login'),
  facebook('Facebook', 'facebook_login'),
  fusion('本机号码一键登录', 'verify_with_fusion_auth_token');

  const LoginMethod(this.label, this.endpoint);
  final String label;
  final String endpoint;
}

class PhoneFallback implements Exception {
  const PhoneFallback();
}

const nativeAuth = MethodChannel('memo/auth');
const fusionHost = MethodChannel('memo/auth/host');

Future<Map<String, dynamic>> providerProof(LoginMethod method) async {
  switch (method) {
    case LoginMethod.apple:
      final proof = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email],
      );
      if ((proof.identityToken ?? '').isEmpty ||
          (proof.userIdentifier ?? '').isEmpty) {
        throw StateError('Apple 未返回完整身份凭证');
      }
      return {
        'userId': proof.userIdentifier,
        'identityToken': proof.identityToken,
        if ((proof.email ?? '').isNotEmpty) 'email': proof.email,
      };
    case LoginMethod.facebook:
      if (const String.fromEnvironment('FACEBOOK_APP_ID').isEmpty ||
          const String.fromEnvironment('FACEBOOK_CLIENT_TOKEN').isEmpty) {
        throw StateError('请先配置 Facebook App ID 和 Client Token');
      }
      if (Platform.isIOS) {
        final random = Random.secure();
        final nonce = base64UrlEncode(
          List.generate(32, (_) => random.nextInt(256)),
        ).replaceAll('=', '');
        final login = await FacebookAuth.instance.login(
          permissions: const ['public_profile', 'email'],
          loginTracking: LoginTracking.limited,
          nonce: nonce,
        );
        if (login.status == LoginStatus.cancelled) {
          throw StateError('已取消 Facebook 登录');
        }
        final proof = login.accessToken;
        if (login.status != LoginStatus.success ||
            proof is! LimitedToken ||
            proof.tokenString.isEmpty ||
            proof.nonce != nonce) {
          throw StateError('Facebook 未返回本次登录的有效身份凭证');
        }
        return {'authenticationToken': proof.tokenString, 'nonce': nonce};
      }
      final token = await const MethodChannel('viitorcam/facebook')
          .invokeMethod<String>('login');
      if (token == null || token.isEmpty) throw StateError('Facebook 授权未完成');
      return {'accessToken': token};
    case LoginMethod.alipay:
      final reply = await nativeAuth.invokeMapMethod<String, dynamic>(
        'alipayLogin',
      );
      final code = reply?['authCode'];
      if (reply?['ok'] != true || code is! String || code.isEmpty) {
        throw StateError('支付宝授权未完成，请检查应用配置或重试');
      }
      return {'auth_code': code};
    case LoginMethod.wechat:
      const id = String.fromEnvironment('WECHAT_APP_ID');
      const link = String.fromEnvironment('WECHAT_UNIVERSAL_LINK');
      if (id.isEmpty || (Platform.isIOS && link.isEmpty)) {
        throw StateError('请先配置微信 App ID 和 iOS Universal Link');
      }
      final sdk = Fluwx();
      if (!await sdk.registerApi(appId: id, universalLink: link)) {
        throw StateError('微信注册失败');
      }
      final state = base64UrlEncode(
        List.generate(24, (_) => Random.secure().nextInt(256)),
      );
      final result = Completer<WeChatAuthResponse>();
      final subscription = sdk.addSubscriber((event) {
        if (event is WeChatAuthResponse && !result.isCompleted) {
          result.complete(event);
        }
      });
      try {
        if (!await sdk.authBy(
          which: NormalAuth(scope: 'snsapi_userinfo', state: state),
        )) {
          throw StateError('无法打开微信');
        }
        final reply = await result.future.timeout(const Duration(minutes: 3));
        if (reply.state != state ||
            reply.errCode != 0 ||
            (reply.code ?? '').isEmpty) {
          throw StateError('微信授权未完成');
        }
        return {'code': reply.code};
      } finally {
        subscription.cancel();
      }
    case LoginMethod.email:
    case LoginMethod.fusion:
      throw StateError('此方式使用独立的登录流程');
  }
}
