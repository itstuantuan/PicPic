import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:viitor_cam/core/client_analytics.dart';
import 'package:viitor_cam/core/client_log_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'first open occurs once and repeat launches include elapsed days',
    () async {
      SharedPreferences.setMockInitialValues({});
      final events = <(String, Map<String, Object?>)>[];
      Future<void> launch() => ClientAnalytics.recordLaunch(
        platform: 'ios',
        device: Future.value('test-device'),
        report: (name, properties) async => events.add((name, properties)),
      );
      await launch();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        'analytics.lastActiveMs',
        DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      );
      await launch();
      expect(events.map((e) => e.$1), [
        'user_first_open',
        'session_start',
        'session_start',
      ]);
      expect(events.first.$2['device_id'], 'test-device');
      expect(events[1].$2.containsKey('days_since_last_active'), isFalse);
      expect(events.last.$2['days_since_last_active'], 2);
      expect(events.last.$2['launch_type'], 'iOS');
    },
  );

  const signatures = {
    'android': '48cb9d31317dca79dd1f281850aca59d',
    'ios': '5c2ec2c751c8aa9491e5db4303a8d3ae',
  };
  for (final entry in signatures.entries) {
    test('posts the ${entry.key} event envelope', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['Content-Type'], contains('application/json'));
        final body = jsonDecode(request.body);
        expect(
          request.url,
          ClientLogGateway.endpoint(entry.key, body['timestamp'], 'test-key'),
        );
        expect(body['source'], 'viitorcam');
        expect(body['platform'], entry.key == 'ios' ? 'iOS' : 'Android');
        expect(body['env'], 'test');
        expect(body['userId'], 'test-user');
        expect(body['base']['deviceId'], 'test-device');
        expect(body['base']['bundleID'], 'com.poseguide.viitorcam');
        expect(body['properties'], {'route': '/camera'});
        return http.Response('OK', 200);
      });
      final response = await http.runWithClient(
        () => ClientLogGateway.post(
          platform: entry.key,
          key: 'test-key',
          name: 'screen_view',
          properties: {'route': '/camera'},
          env: 'test',
          bundleId: 'com.poseguide.viitorcam',
          version: '1.0.0',
          build: '1',
          osVersion: 'test',
          deviceId: 'test-device',
          userId: 'test-user',
        ),
        () => client,
      );
      expect(response.statusCode, 200);
    });
    test('signs the ${entry.key} client log request', () {
      final uri = ClientLogGateway.endpoint(entry.key, 1700000000, 'test-key');
      expect(uri.origin, 'https://httpagent.viitor.info');
      expect(uri.path, '/log');
      expect(uri.queryParameters, {
        'pid': '0',
        'tag': 'viitorcam.${entry.key}.client.log',
        'timestamp': '1700000000',
        'signature': entry.value,
      });
    });
  }
}
