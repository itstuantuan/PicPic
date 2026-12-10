import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

void main() {
  test('会员事件和状态同时返回 401 时只通知一次续签', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var renewals = 0;
    final api = MembershipApi(
      baseUrl: 'http://127.0.0.1:${server.port}',
      businessToken: 'expired',
      onUnauthorized: () => renewals++,
    );
    addTearDown(() async {
      api.close();
      await server.close(force: true);
    });
    server.listen((r) {
      r.response.statusCode = HttpStatus.unauthorized;
      r.response.close();
    });
    await Future.wait([
      expectLater(api.membershipEvents().drain<void>(), throwsException),
      expectLater(api.status(), throwsException),
    ]);
    expect(renewals, 1);
    expect(api.unauthorized, isTrue);
  });

  test(
    'membership updates arrive over a single open HTTP connection',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final api = MembershipApi(
        baseUrl: 'http://127.0.0.1:${server.port}',
        businessToken: 'test',
      );
      final connected = Completer<HttpResponse>();
      var requests = 0;
      server.listen((r) async {
        requests++;
        expect(r.uri.path, '/me/membership/events');
        expect(r.headers.value(HttpHeaders.authorizationHeader), 'Bearer test');
        r.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'text/event-stream',
        );
        r.response.bufferOutput = false;
        r.response.write('data: {"active":false}\n\n');
        await r.response.flush();
        connected.complete(r.response);
      });
      final updates = StreamIterator(api.membershipEvents());
      try {
        expect(await updates.moveNext(), isTrue);
        expect(updates.current['active'], isFalse);
        final response = await connected.future;
        response.write(': keepalive\n\ndata: {"active":true}\n\n');
        await response.flush();
        expect(await updates.moveNext(), isTrue);
        expect(updates.current['active'], isTrue);
        expect(requests, 1);
        await response.close();
      } finally {
        api.close();
        await updates.cancel();
        await server.close(force: true);
      }
    },
  );
  test(
    'submission returns billing acceptance independently of membership',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final api = MembershipApi(
        baseUrl: 'http://127.0.0.1:${server.port}',
        businessToken: 'test',
      );
      addTearDown(() async {
        api.close();
        await server.close(force: true);
      });
      final responses = [
        {'pending': true},
        {'fulfilledTransactionId': 'another'},
        {'subscriptionId': 'created'},
        {'expiredTransactionId': 'another'},
        {'subscriptionId': 'restored'},
      ];
      final paths = <String>[];
      final bodies = <dynamic>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        bodies.add(jsonDecode(await utf8.decoder.bind(request).join()));
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'code': 0, 'data': responses[paths.length - 1]}),
        );
        await request.response.close();
      });
      for (final expected in [false, false, true, false, true]) {
        expect(
          await api.verifyApple('monthly', 'transaction', restore: expected) ==
              AppleConfirmation.accepted,
          expected,
        );
      }
      expect(paths, [
        '/purchase',
        '/purchase',
        '/restore',
        '/purchase',
        '/restore',
      ]);
      expect(
        bodies,
        everyElement({
          'productNo': 'monthly',
          'payToken': 'transaction',
          'transactionId': 'transaction',
        }),
      );
    },
  );
}
