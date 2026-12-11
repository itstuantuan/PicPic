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
  Duration? get businessLifetime => null;
  @override
  Future<AccountSession?> verifySession(AccountSession value) async => value;
  @override
  Future<AccountSession?> restoreSession() async => null;
  @override
  Future<void> preparePhoneLoginConnection() async {}
  @override
  int resendSeconds(String phone) => 0;
}

class _RestoredAccount extends _Account {
  _RestoredAccount({this.businessLifetime, this.failures = 0});
  final int failures;
  @override
  final Duration? businessLifetime;
  int exchanges = 0;
  @override
  Future<AccountSession?> restoreSession() =>
      additionalLogin(LoginMethod.apple);
  @override
  Future<AccountSession?> verifySession(AccountSession value) async {
    exchanges++;
    if (exchanges <= failures) throw StateError('验证失败');
    return value;
  }
}

class _SmsAccount extends _Account {
  int remaining = 0;
  @override
  int resendSeconds(String phone) => remaining;
  @override
  Future<void> sendPhoneVerify({
    required String phone,
    String ip = '',
    String utmSource = '',
    String? lang,
    CancelToken? cancelToken,
  }) async {
    expect(phone, '86-13800000000');
    remaining = 60;
  }

  @override
  Future<AccountSession> phoneVerifyLogin({
    required String phone,
    required String code,
    String ip = '',
    String? uuid,
    CancelToken? cancelToken,
  }) async {
    expect(code, '444444');
    throw const AccountException(3, AccountOperation.login);
  }
}

void main() {
  for (final (lifetime, interval) in [
    (const Duration(days: 180), const Duration(days: 30)),
    (const Duration(hours: 1), const Duration(minutes: 59, seconds: 30)),
  ]) {
    testWidgets('有效期 $lifetime 的会话每隔 $interval 续签', (tester) async {
      final service = _RestoredAccount(businessLifetime: lifetime);
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGate(service: service, builder: (_, _) => const Text('主页')),
        ),
      );
      await tester.pump();
      const second = Duration(seconds: 1);
      for (var count = 1; count <= 2; count++) {
        await tester.pump(interval - second);
        expect(service.exchanges, count);
        await tester.pump(second);
        expect(service.exchanges, count + 1);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('并发 401 只续签一次，新会话仍被拒绝则返回登录页', (tester) async {
    final service = _RestoredAccount();
    late VoidCallback reject;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          service: service,
          builder: (_, onUnauthorized) {
            reject = onUnauthorized;
            return const Text('订阅');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final stale = reject;
    stale();
    stale();
    await tester.pumpAndSettle();
    expect(service.exchanges, 2);
    stale();
    reject();
    await tester.pumpAndSettle();
    expect(find.text('通过 Apple 继续'), findsOneWidget);
    expect(service.exchanges, 2);
  });

  for (final failures in [1, 2]) {
    testWidgets('会话验证失败 $failures 次时自动重试一次', (tester) async {
      final service = _RestoredAccount(failures: failures);
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGate(service: service, builder: (_, _) => const Text('主页')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(service.exchanges, 2);
      expect(find.text(failures == 1 ? '主页' : '通过 Apple 继续'), findsOneWidget);
    });
  }

  testWidgets('手机号与验证码格式、出错提示及独立倒计时', (t) async {
    t.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final service = _SmsAccount();
    await t.pumpWidget(
      MaterialApp(
        home: OnboardingLoginFlow(
          previewPlan: true,
          service: service,
          onLogin: (_) {},
        ),
      ),
    );
    await t.tap(find.byTooltip('保存方案并登录'));
    await t.pumpAndSettle();
    final phone = find.byType(TextField).first,
        code = find.byType(TextField).last;
    await t.enterText(phone, '119292992929');
    await t.pump();
    expect(find.text('请输入有效的手机号'), findsOneWidget);
    await t.enterText(phone, '13800000000');
    await t.pump();
    expect(find.text('138 0000 0000'), findsOneWidget);
    await t.enterText(code, '03801');
    await t.pump();
    expect(find.text('03801'), findsOneWidget);
    await t.tap(find.text('获取验证码'));
    await t.pump();
    expect(find.text('60 秒后重试'), findsOneWidget);
    expect(find.text('《用户协议》'), findsOneWidget);
    expect(find.text('《隐私政策》'), findsOneWidget);
    await t.tap(find.text('我已阅读并同意'));
    await t.enterText(code, '444444');
    await t.tap(find.text('使用手机号登录'));
    await t.pump();
    expect(find.text('验证码有误，请重试'), findsOneWidget);
    expect(find.text('444444'), findsOneWidget);
    service.remaining = 39;
    await t.pump(const Duration(seconds: 1));
    expect(find.text('39 秒后重试'), findsOneWidget);
    service.remaining = 0;
    await t.pump(const Duration(seconds: 1));
    expect(find.text('获取验证码'), findsOneWidget);
    expect(find.text('验证码有误，请重试'), findsOneWidget);
  });
  testWidgets('方案页进入登录页并可返回，保留旅行方案', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingLoginFlow(
          service: _Account(),
          previewPlan: true,
          onLogin: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('自然随性的旅行写真'), findsOneWidget);
    await tester.tap(find.byTooltip('保存方案并登录'));
    await tester.pumpAndSettle();
    expect(find.text('输入手机号'), findsOneWidget);
    expect(find.text('获取验证码'), findsOneWidget);
    expect(find.text('请输入验证码'), findsOneWidget);
    expect(find.text('本机号码一键登录'), findsNothing);
    await tester.tap(find.text('使用手机号登录'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('自然随性的旅行写真'), findsOneWidget);
  });

  testWidgets('海外入口通过 Apple 登录后进入主页', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGate(
            service: _Account(),
            builder: (_, _) => const Text('主页'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('其他登录方式'), findsNothing);
      await tester.tap(find.text('通过 Apple 继续'));
      await tester.pumpAndSettle();
      expect(find.text('主页'), findsNothing);
      await tester.tap(find.text('同意并继续'));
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
            builder: (_, _) => const Text('已登录'),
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
      expect(find.text('本机号码一键登录'), findsNothing);
      expect(find.text('使用手机号登录'), cn ? findsOneWidget : findsNothing);
      expect(find.text('通过 Apple 继续'), findsOneWidget);
      expect(find.text('已登录'), findsNothing);
    });
  }
}
