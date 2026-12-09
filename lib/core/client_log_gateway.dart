import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

abstract final class ClientLogGateway {
  static Uri endpoint(String platform, int timestamp, String key) {
    final tag = 'viitorcam.$platform.client.log';
    final signature = md5.convert(utf8.encode('0:$tag:$key:$timestamp'));
    return Uri.https('httpagent.viitor.info', '/log', {
      'pid': '0',
      'tag': tag,
      'timestamp': timestamp.toString(),
      'signature': signature.toString(),
    });
  }

  static Future<http.Response> post({
    required String platform,
    required String key,
    required String name,
    required Map<String, Object?> properties,
    required String env,
    required String bundleId,
    required String version,
    required String build,
    required String osVersion,
    String? deviceId,
    String? userId,
  }) async {
    final now = DateTime.now().toUtc();
    final timestamp = now.millisecondsSinceEpoch ~/ 1000;
    final client = http.Client();
    try {
      return await client
          .post(
            endpoint(platform, timestamp, key),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event_name': name,
              'event_type': 'client',
              'source': 'viitorcam',
              'platform': platform == 'ios' ? 'iOS' : 'Android',
              'device': platform,
              'app_version': version,
              'os_version': osVersion,
              'env': env,
              'timestamp': timestamp,
              'eventTimeDate': now
                  .toIso8601String()
                  .substring(0, 19)
                  .replaceFirst('T', ' '),
              'base': {
                'bundleID': bundleId,
                'deviceId': ?deviceId,
                'ua': 'vc=$version&env=$env&build=$build',
              },
              if (userId != null && userId.isNotEmpty) 'userId': userId,
              'properties': properties,
            }),
          )
          .timeout(const Duration(seconds: 30));
    } finally {
      client.close();
    }
  }
}
