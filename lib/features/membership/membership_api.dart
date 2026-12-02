import 'package:dio/dio.dart';

/// Local Gin integration. The mock account is independent of the app login.
class MembershipApi {
  static const token = String.fromEnvironment(
    'GIN_TEST_TOKEN',
    defaultValue: 'local-alice',
  );
  MembershipApi({
    String? businessToken,
    String baseUrl = 'http://127.0.0.1:8180',
    this.fixtureOwner = 'local-alice',
  }) : _client = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 5),
           receiveTimeout: const Duration(seconds: 10),
           headers: {'Authorization': 'Bearer ${businessToken ?? token}'},
         ),
       );

  final String fixtureOwner;
  final Dio _client;

  Future<List<Map<String, dynamic>>> plans() async {
    final response = await _client.get('/plans');
    return (response.data['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> status() async {
    final response = await _client.get(
      '/me/membership',
      queryParameters: {'refresh': 1},
    );
    return response.data['data'] as Map<String, dynamic>;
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

  Future<bool> verifyApple(
    String product,
    String proof,
    String transactionId, {
    required bool restore,
  }) async {
    final response = await _client.post(
      restore ? '/restore' : '/purchase',
      data: {
        'productNo': product,
        'payToken': proof,
        'transactionId': transactionId,
      },
    );
    final data = response.data['data'];
    return response.data['code'] == 0 &&
        data is Map &&
        data['fulfilledTransactionId'] == transactionId;
  }

  void close() => _client.close(force: true);
}
