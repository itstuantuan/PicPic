import 'dart:io';
import 'dart:convert';

import 'package:viitor_cam/features/auth/account_service.dart';
import 'package:viitor_cam/core/network/api_client.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/business_api.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

class FixtureStore implements SessionStore {
  AccountSession? session;
  @override
  Future<AccountSession?> read() async => session;
  @override
  Future<void> write(AccountSession value) async {
    session = value;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

// Run against an isolated mock database; this test deletes its fixture user.
void main() {
  test('业务客户端通过 Gin 完成收藏、购买、恢复与测试账号注销', () async {
    final url = Platform.environment['VIITORCAM_TEST_GIN_URL']!;
    final authority = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => authority.close(force: true));
    authority.listen((r) async {
      await r.drain<void>();
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode({
          'status': 0,
          'data': {
            'registered': 0,
            'uid': '1',
            'nick': 'Alice',
            'phone': '86-15010887212',
            'product': 'ViiTorCam',
            'platform': 'ios',
            'token': 'fixture-alice',
          },
        }),
      );
      await r.response.close();
    });
    final login = AccountService(
      client: ApiClient(
        baseUrl: 'http://127.0.0.1:${authority.port}',
        signer: const RequestSigner(
          product: 'ViiTorCam',
          platform: 'ios',
          secretKey: 'fixture',
        ),
      ),
      store: FixtureStore(),
    );
    final session = await login.phoneVerifyLogin(
      phone: '86-15010887212',
      code: '123456',
      uuid: 'device',
    );
    final alice = BusinessApi(url, session.token);
    final bob = BusinessApi(url, 'fixture-bob');
    final billing = MembershipApi(
      baseUrl: url,
      businessToken: session.token,
      fixtureOwner: 'fixture-1',
    );
    addTearDown(() {
      alice.close();
      bob.close();
      billing.close();
    });
    await alice.favorite('stand', true);
    expect(await alice.favorites(), {'stand'});
    expect(await bob.favorites(), isEmpty);
    await alice.favorite('stand', false);
    expect(await alice.favorites(), isEmpty);
    final product = (await billing.plans()).single['productNo'] as String;
    await billing.submit(product, restore: false);
    final member = await billing.status();
    expect(member['active'], true);
    await billing.submit(product, restore: true);
    expect((await billing.status())['endAt'], member['endAt']);
    await alice.deleteAccount();
    await expectLater(
      alice.favorites(),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          401,
        ),
      ),
    );
    expect(await bob.favorites(), isEmpty);
  });
}
