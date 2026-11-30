import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/auth/account_service.dart';
import 'package:viitor_cam/features/auth/auth_gate.dart';

class _Account extends Fake implements AccountService {
  @override
  Future<AccountSession?> restoreSession() async => null;
  @override
  Future<void> preparePhoneLoginConnection() async {}
  @override
  int resendSeconds(String phone) => 0;
}

void main() {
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
