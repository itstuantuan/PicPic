import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/config/app_env.dart';

class BusinessApi {
  BusinessApi(String baseUrl, String token)
    : _dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          headers: {'Authorization': 'Bearer $token'},
          followRedirects: false,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 10),
        ),
      ) {
    final u = Uri.parse(baseUrl);
    if (u.scheme != 'https' &&
        !(kDebugMode && u.scheme == 'http' && u.host == '127.0.0.1')) {
      throw ArgumentError('业务接口需要 HTTPS 或本机调试地址');
    }
  }
  static BusinessApi? forSession(String token) =>
      AppEnv.apiBaseUrl.isEmpty ? null : BusinessApi(AppEnv.apiBaseUrl, token);
  final Dio _dio;
  Future<Set<String>> favorites() async =>
      ((await _dio.get('/me/favorites')).data['data'] as List)
          .cast<String>()
          .toSet();
  Future<void> favorite(String id, bool save) async {
    final path = '/me/favorites/${Uri.encodeComponent(id)}';
    if (save) {
      await _dio.put(path);
    } else {
      await _dio.delete(path);
    }
  }

  Future<void> reportDiagnostics(List<Map<String, Object?>> records) async {
    final response = await _dio.post(
      '/diagnostics',
      data: {'records': records},
    );
    if (response.data['code'] != 0) throw StateError('上报失败');
  }

  Future<void> deleteAccount() async {
    await _dio.delete('/me/account');
  }

  void close() => _dio.close(force: true);
}
