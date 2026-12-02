import 'package:dio/dio.dart';
import 'package:viitor_cam/features/auth/additional_login.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/auth/account_service.dart';
import 'package:viitor_cam/features/auth/auth_gate.dart';

class _Account extends Fake implements AccountService {
  @override
  Future<AccountSession> additionalLogin(
    LoginMethod method, {
    String email = '',
    String password = '',
    bool fusionConsent = false,
    CancelToken? cancelToken,
  }) async => const AccountSession(
    registered: 0,
    uid: 'test',
    nick: '',
    avatar: '',
    phone: '',
    product: 'ViiTorCam',
    platform: 'ios',
    token: 'test-token',
  );

  @override
  Future<AccountSession?> restoreSession() async => null;
  @override
  Future<void> preparePhoneLoginConnection() async {}
  @override
  int resendSeconds(String phone) => 0;
}

void main() {
  testWidgets('iOS 展示 Facebook，Apple 登录成功后进入主页', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGate(service: _Account(), builder: (_) => const Text('主页')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('其他登录方式'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Facebook'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Apple'));
      await tester.pumpAndSettle();
      expect(find.text('主页'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final locale in [
    const Locale('en', 'CN'),
    const Locale('zh', 'US'),
    const Locale('zh', 'HK'),
    const Locale('zh'),
  ]) {
    testWidgets('设备地区选择登录入口 $locale', (tester) async {
      tester.platformDispatcher.localeTestValue = locale;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGate(
            service: _Account(),
            builder: (_) => const Text('已登录'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cn = locale.countryCode == 'CN';
      expect(find.text('获取验证码'), cn ? findsOneWidget : findsNothing);
      expect(
        find.text('Sign in with Google'),
        cn ? findsNothing : findsOneWidget,
      );
      expect(find.text('已登录'), findsNothing);
    });
  }
}
