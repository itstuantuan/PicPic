import 'dart:convert';

import 'package:dio/dio.dart';

enum AppleConfirmation { pending, accepted, otherAccount }

/// Local Gin integration. The mock account is independent of the app login.
class MembershipApi {
  static const token = String.fromEnvironment(
    'GIN_TEST_TOKEN',
    defaultValue: 'local-alice',
  );
  MembershipApi({
    String? businessToken,
    void Function()? onUnauthorized,
    String baseUrl = 'http://127.0.0.1:8180',
    this.fixtureOwner = 'local-alice',
  }) : _client = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 5),
           receiveTimeout: const Duration(seconds: 10),
           headers: {'Authorization': 'Bearer ${businessToken ?? token}'},
         ),
       ) {
    _client.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) {
          if (error.response?.statusCode == 401 && !_unauthorized) {
            _unauthorized = true;
            onUnauthorized?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  bool _unauthorized = false;
  bool get unauthorized => _unauthorized;
  final String fixtureOwner;
  final Dio _client;

  Future<List<Map<String, dynamic>>> plans() async {
    final response = await _client.get('/plans');
    return (response.data['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> status() async {
    final response = await _client.get('/me/membership');
    return response.data['data'] as Map<String, dynamic>;
  }

  Future<Map<String, String>> historicalPeriods(
    List<Map<String, Object>> periods,
  ) async {
    final response = await _client.post(
      '/me/membership/history',
      data: {'periods': periods},
    );
    return Map<String, String>.from(response.data['data'] as Map);
  }

  Stream<Map<String, dynamic>> membershipEvents() async* {
    final response = await _client.get<ResponseBody>(
      '/me/membership/events',
      options: Options(
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    final lines = response.data!.stream
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (line.startsWith('data: ')) {
        yield jsonDecode(line.substring(6)) as Map<String, dynamic>;
      }
    }
  }

  Future<void> submit(String product, {required bool restore}) async {
    await _client.post(
      restore ? '/restore' : '/purchase',
      data: {
        'productNo': product,
        'payToken': 'flutter-demo/$fixtureOwner/$product',
      },
    );
  }

  Future<String> purchaseAccount() async {
    final response = await _client.get('/me/purchase-account');
    return response.data['data']['appAccountToken'] as String;
  }

  Future<AppleConfirmation> verifyApple(
    String product,
    String transactionId, {
    required bool restore,
    String? accountToken,
  }) async {
    final response = await _client.post(
      restore ? '/restore' : '/purchase',
      data: {
        'productNo': product,
        'payToken': transactionId,
        'transactionId': transactionId,
        'appAccountToken': ?accountToken,
      },
      options: Options(validateStatus: (code) => code == 200 || code == 409),
    );
    if (response.statusCode == 409) return AppleConfirmation.otherAccount;
    final data = response.data['data'];
    if (response.data['code'] == 0 && data is Map) {
      if (data['subscriptionId'] is String &&
          (data['subscriptionId'] as String).isNotEmpty) {
        return AppleConfirmation.accepted;
      }
    }
    return AppleConfirmation.pending;
  }

  void close() => _client.close(force: true);
}
