import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/membership/membership_api.dart';

void main() {
  test(
    'Apple transaction requires matching fulfillment for purchase and restore',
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
        {'subscriptionId': 'created'},
        {'fulfilledTransactionId': 'another'},
        {'fulfilledTransactionId': 'transaction'},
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
      for (final expected in [false, false, true]) {
        expect(
          await api.verifyApple(
            'monthly',
            'proof',
            'transaction',
            restore: expected,
          ),
          expected,
        );
      }
      expect(paths, ['/purchase', '/purchase', '/restore']);
      expect(bodies.last, {
        'productNo': 'monthly',
        'payToken': 'proof',
        'transactionId': 'transaction',
      });
    },
  );
}
