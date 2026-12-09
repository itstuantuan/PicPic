import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';

import 'additional_login.dart';

import '../../core/config/app_env.dart';
import '../../core/network/api_client.dart';
import 'models/account_models.dart';
import 'auth_debug_log.dart';
import 'device_uuid.dart';
import 'google_identity.dart';
import 'session_store.dart';

export 'models/account_models.dart';
export 'session_store.dart';
export 'google_identity.dart';

const loginTermsUrl = 'https://cam.viitor.com/terms/';
const loginPrivacyUrl = 'https://cam.viitor.com/privacy/';

final account = AccountService(
  client: ApiClient(
    baseUrl: AppEnv.accountBaseUrl,
    signer: RequestSigner(
      product: AppEnv.apiProduct,
      platform: AppEnv.apiPlatform,
      secretKey: AppEnv.apiSecretKey,
    ),
  ),
  store: SecureSessionStore(
    namespace:
        '${AppEnv.name}.${AppEnv.accountBaseUrl}.${AppEnv.apiProduct}.${AppEnv.apiPlatform}',
  ),
);

class AccountService {
  AccountService({
    required this.client,
    required this.store,
    DateTime Function()? clock,
    this.deviceUuidProvider = readDeviceUuid,
    this.authenticateProvider = providerProof,
    GoogleIdentityProvider? googleIdentity,
  }) : _clock = clock ?? DateTime.now,
       googleIdentity = googleIdentity ?? NativeGoogleIdentityProvider();

  final Future<Map<String, dynamic>> Function(LoginMethod) authenticateProvider;
  final ApiClient client;
  final SessionStore store;
  final GoogleIdentityProvider googleIdentity;
  final Future<String?> Function(String platform) deviceUuidProvider;
  final DateTime Function() _clock;
  final Map<String, DateTime> _nextSend = {};
  final Set<String> _sending = {};
  bool _sessionBusy = false;
  AccountSession? _session;

  /// 本地凭证，不代表服务器已验证 token 仍有效。
  AccountSession? get session => _session;

  /// 在输入手机号前尝试连接账号服务，给 iOS 提前展示联网授权的机会。
  Future<void> preparePhoneLoginConnection() async {
    final base = Uri.tryParse(client.dio.options.baseUrl);
    if (base == null ||
        base.host.isEmpty ||
        (base.scheme != 'https' && base.scheme != 'http')) {
      return;
    }
    // HEAD 只访问账号域名，不经过业务签名，不携带手机号或登录凭证。
    const timeout = Duration(seconds: 5);
    final probe = Dio(
      BaseOptions(
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
        followRedirects: false,
        validateStatus: (_) => true,
      ),
    );
    try {
      AuthDebugLog.event('Phone login connection probe START');
      await probe.head<void>('${base.origin}/');
    } on DioException catch (error, stack) {
      AuthDebugLog.error('Phone login connection probe', error, stack);
    } finally {
      probe.close(force: true);
    }
  }

  RequestSigner get _signer {
    final signer = client.signer;
    if (signer == null ||
        signer.secretKey.isEmpty ||
        signer.product.trim().isEmpty ||
        !{'ios', 'android', 'web'}.contains(signer.platform)) {
      throw StateError('请配置账号接口的产品、平台和对应签名密钥');
    }
    return signer;
  }

  static String normalizePhone(String phone) {
    final value = phone.trim();
    if (!RegExp(r'^[1-9][0-9]{0,2}-[0-9]+$').hasMatch(value)) {
      throw ArgumentError('手机号格式应为 国家区号-手机号码');
    }
    return value;
  }

  int resendSeconds(String phone) {
    final until = _nextSend[phone.trim()];
    if (until == null) return 0;
    final milliseconds = until.difference(_clock()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  Map<String, dynamic> _body(String phone, String ip) {
    final signer = _signer;
    return {
      'phone': phone,
      'ip': ip.trim(),
      'product': signer.product,
      'platform': signer.platform,
    };
  }

  Future<void> sendPhoneVerify({
    required String phone,
    String ip = '',
    String utmSource = '',
    String? lang,
    CancelToken? cancelToken,
  }) async {
    final normalized = normalizePhone(phone);
    final body = _body(normalized, ip);
    if (_sending.contains(normalized) || resendSeconds(normalized) > 0) {
      throw const AccountException(2, AccountOperation.sendCode);
    }
    _sending.add(normalized);
    try {
      await _post(
        '/account/send_phone_verify',
        {...body, 'utm_source': utmSource, 'lang': ?lang},
        AccountOperation.sendCode,
        cancelToken,
      );
      _nextSend[normalized] = _clock().add(const Duration(seconds: 60));
    } on AccountException catch (error) {
      if (error.status == 2) {
        _nextSend[normalized] = _clock().add(const Duration(seconds: 60));
      }
      rethrow;
    } finally {
      _sending.remove(normalized);
    }
  }

  Future<AccountSession> phoneVerifyLogin({
    required String phone,
    required String code,
    String ip = '',
    String? uuid,
    CancelToken? cancelToken,
  }) => _withSessionLock(() async {
    final normalized = normalizePhone(phone);
    final body = _body(normalized, ip);
    if (code.trim().isEmpty) throw ArgumentError('验证码不能为空');
    final deviceId = await _deviceUuid(uuid: uuid);
    final response = await _post(
      '/account/phone_verify_login',
      {
        ...body,
        'code': code.trim(),
        if (deviceId != null && deviceId.isNotEmpty) 'uuid': deviceId,
      },
      AccountOperation.login,
      cancelToken,
    );
    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw ApiDecodeException('登录成功响应缺少 data');
    }
    final result = AccountSession.fromJson(data);
    if (result.product != _signer.product ||
        result.platform != _signer.platform ||
        result.phone != normalized) {
      throw ApiDecodeException('登录响应的账号、产品或平台与请求不一致');
    }
    await store.write(result);
    _session = result;
    return result;
  });

  Future<String?> _deviceUuid({String? uuid}) async {
    final platform = _signer.platform;
    final value =
        (uuid ??
                (platform == 'web' ? null : await deviceUuidProvider(platform)))
            ?.trim();
    if (platform != 'web' && (value == null || value.isEmpty)) {
      throw StateError('无法获取设备标识，请稍后重试');
    }
    return value;
  }

  /// Google ID Token 仅用于向账号服务换取业务 token，不用于本地登录判定。
  Future<AccountSession> googleLogin({
    String ip = '',
    String utmSource = '',
    CancelToken? cancelToken,
  }) => _withSessionLock(() async {
    final signer = _signer;
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    final deviceId = await _deviceUuid();
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    AuthDebugLog.event('Google 原生授权 START');
    final proof = await googleIdentity.authenticate(signer.platform);
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    if (proof.email.trim().isEmpty || proof.idToken.isEmpty) {
      throw const GoogleLoginException(
        'missing_credential',
        'Google 未返回完整登录凭证',
      );
    }
    AuthDebugLog.event('Google 原生授权 OK，开始账号凭证交换');
    final response = await _post(
      '/account/google_login',
      {
        'email': proof.email,
        'idToken': proof.idToken,
        'ip': ip.trim(),
        'utm_source': utmSource,
        if (deviceId != null && deviceId.isNotEmpty) 'uuid': deviceId,
        'product': signer.product,
        'platform': signer.platform,
      },
      AccountOperation.googleLogin,
      cancelToken,
    );
    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw ApiDecodeException('Google 登录成功响应缺少 data');
    }
    final result = AccountSession.fromJson(data);
    if (result.product != signer.product ||
        result.platform != signer.platform ||
        result.email.toLowerCase() != proof.email.toLowerCase()) {
      throw ApiDecodeException('Google 登录响应的账号、产品或平台与请求不一致');
    }
    await store.write(result);
    _session = result;
    return result;
  });

  Future<AccountSession> additionalLogin(
    LoginMethod method, {
    String email = '',
    String password = '',
    bool fusionConsent = false,
    CancelToken? cancelToken,
  }) => _withSessionLock(() async {
    final signer = _signer;
    if (method == LoginMethod.email &&
        (email.trim().isEmpty || password.isEmpty)) {
      throw StateError('请输入邮箱和密码');
    }
    final common = {
      'uuid': await _deviceUuid(),
      'product': signer.product,
      'platform': signer.platform,
    };
    Future<Map<String, dynamic>> post(
      String endpoint,
      Map<String, dynamic> fields,
    ) => _post(
      '/account/$endpoint',
      {...common, ...fields},
      AccountOperation.providerLogin,
      cancelToken,
    );
    final Map<String, dynamic> data;
    if (method == LoginMethod.fusion) {
      if (!fusionConsent) throw StateError('需要同意一键登录服务协议');
      const scheme = String.fromEnvironment('FUSION_SCHEME_CODE');
      const terms = loginTermsUrl;
      const privacy = loginPrivacyUrl;
      if ([scheme, terms, privacy].any((v) => v.isEmpty)) {
        throw StateError('请先配置一键登录方案和协议地址');
      }
      Future<String> fetch() async {
        final reply = await post('get_fusion_auth_token', {
          if (signer.platform == 'android') 'dev': false,
        });
        final token = reply['token'];
        if (token is! String || token.isEmpty) {
          throw StateError('账号服务未返回一键登录凭证');
        }
        return token;
      }

      final token = await fetch();
      fusionHost.setMethodCallHandler((call) async {
        if (call.method == 'fetchFusionToken') return fetch();
        if (call.method == 'debugLog') return null;
        if (call.method == 'verifyFusionToken') {
          final proof = call.arguments['maskToken'];
          if (proof is! String || proof.isEmpty) throw StateError('运营商凭证为空');
          return post(method.endpoint, {'VerifyToken': proof});
        }
        throw MissingPluginException();
      });
      try {
        final reply = await nativeAuth.invokeMapMethod<String, dynamic>(
          'oneClickLogin',
          {
            'fusionToken': token,
            'schemeCode': scheme,
            'privacyChecked': false,
            'hostConsent': fusionConsent,
            'termsURL': terms,
            'privacyURL': privacy,
          },
        );
        if (reply?['fallbackPhone'] == true) throw const PhoneFallback();
        if (reply?['ok'] != true) throw StateError('一键登录未完成，可使用手机验证码');
        final user = reply?['user'];
        data =
            (user is String ? jsonDecode(user) : user) as Map<String, dynamic>;
      } finally {
        fusionHost.setMethodCallHandler(null);
        await nativeAuth.invokeMethod<void>('dismissOneClickLogin');
      }
    } else {
      final fields = method == LoginMethod.email
          ? {'email': email.trim(), 'password': password}
          : await authenticateProvider(method);
      final response = await post(method.endpoint, fields);
      final user = response['data'];
      if (user is! Map<String, dynamic>) throw ApiDecodeException('登录响应缺少用户信息');
      // Apple 登录可只返回用户信息和业务 token，环境来自本次签名请求。
      data = method == LoginMethod.apple
          ? {
              ...user,
              'registered': user['registered'] ?? 0,
              'nick': user['nick'] ?? '',
              if (user['uid'] is int) 'uid': user['uid'].toString(),
              'product': user['product'] ?? signer.product,
              'platform': user['platform'] ?? signer.platform,
            }
          : user;
    }
    AuthDebugLog.event('${method.label} 开始解析登录响应');
    final session = AccountSession.fromJson(data);
    if (session.product != signer.product ||
        session.platform != signer.platform) {
      throw ApiDecodeException('登录响应的产品或平台不匹配');
    }
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    AuthDebugLog.event('${method.label} 已解析登录响应，开始保存会话');
    try {
      await store.write(session);
    } on PlatformException catch (error) {
      AuthDebugLog.event('${method.label} 保存会话失败（${error.code}）');
      throw StateError('无法保存登录状态（${error.code}）');
    }
    AuthDebugLog.event('${method.label} 会话已保存');
    return _session = session;
  });

  /// 从安全存储读取凭证，供登录入口校验。
  Future<AccountSession?> restoreSession() => _withSessionLock(() async {
    final restored = await store.read();
    if (restored != null &&
        (restored.product != _signer.product ||
            restored.platform != _signer.platform)) {
      await store.clear();
      _session = null;
    } else {
      _session = restored;
    }
    return _session;
  });

  String? businessToken;
  Duration? businessLifetime;

  Future<AccountSession?> verifySession(AccountSession restored) =>
      _withSessionLock(() async {
        businessToken = null;
        businessLifetime = null;
        final business = AppEnv.apiBaseUrl.isNotEmpty;
        final url = Uri.parse(
          business ? AppEnv.apiBaseUrl : client.dio.options.baseUrl,
        );
        if (url.scheme != 'https' &&
            !(kDebugMode && url.scheme == 'http' && url.host == '127.0.0.1')) {
          throw StateError('请配置可信的 HTTPS 服务地址');
        }
        final dio = business
            ? Dio(
                BaseOptions(
                  baseUrl: url.toString(),
                  followRedirects: false,
                  connectTimeout: const Duration(seconds: 5),
                  receiveTimeout: const Duration(seconds: 10),
                  validateStatus: (_) => true,
                ),
              )
            : client.dio;
        try {
          final uuid = await _deviceUuid();
          final reply = await dio.post<dynamic>(
            business ? '/auth/session' : '/account/check_token',
            options: Options(
              validateStatus: (_) => true,
              followRedirects: false,
            ),
            data: {
              'uid': restored.uid,
              'token': restored.token,
              'platform': restored.platform,
              'product': restored.product,
              'uuid': ?uuid,
            },
          );
          final body = reply.data is String
              ? jsonDecode(reply.data as String)
              : reply.data;
          if (body is! Map) throw StateError('账号验证响应异常');
          if (business
              ? reply.statusCode == 401 && body['code'] == 401
              : reply.statusCode == 200 && body['status'] == 4) {
            await store.clear();
            return _session = null;
          }
          final data = body['data'];
          if (reply.statusCode != 200 ||
              data is! Map ||
              body[business ? 'code' : 'status'] != 0) {
            throw StateError('账号验证失败，请重试');
          }
          if (business) {
            final token = data['token'];
            final seconds = data['expiresIn'];
            if (token is! String ||
                token.isEmpty ||
                seconds is! int ||
                seconds <= 0) {
              throw StateError('业务会话响应异常');
            }
            businessToken = token;
            businessLifetime = Duration(seconds: seconds);
          } else if (data['uid'].toString() != restored.uid ||
              data['product'] != restored.product ||
              data['platform'] != restored.platform) {
            throw StateError('账号验证响应不一致');
          }
          return _session = restored;
        } finally {
          if (business) dio.close(force: true);
        }
      });

  /// 清除本地凭证。没有服务端账号注销接口。
  Future<void> logout() => _withSessionLock(() async {
    await store.clear();
    businessToken = null;
    businessLifetime = null;
    _session = null;
  });

  Future<T> _withSessionLock<T>(Future<T> Function() operation) async {
    if (_sessionBusy) throw StateError('登录状态正在更新，请稍后重试');
    _sessionBusy = true;
    try {
      return await operation();
    } finally {
      _sessionBusy = false;
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
    AccountOperation operation,
    CancelToken? cancelToken,
  ) async {
    Map<String, dynamic> response;
    try {
      final raw = await client.post<dynamic>(
        path,
        data: body,
        cancelToken: cancelToken,
        options: Options(extra: {kSkipUnauthorizedHandler: true}),
      );
      AuthDebugLog.responseShape(path, raw);
      Object? decoded = raw;
      if (raw is String) {
        try {
          decoded = jsonDecode(raw);
        } on FormatException {
          throw ApiDecodeException('账号接口返回非 JSON 文本，详见响应结构日志');
        }
        AuthDebugLog.responseShape(path, decoded);
      }
      if (decoded is! Map<String, dynamic>) {
        throw ApiDecodeException('账号接口应返回 JSON 对象，实际为 ${decoded.runtimeType}');
      }
      response = decoded;
    } on DioException catch (error, stack) {
      AuthDebugLog.error('POST $path', error, stack);
      final data = error.response?.data;
      AuthDebugLog.responseShape(path, data);
      if (data is Map<String, dynamic> &&
          data['status'] is int &&
          data['status'] != 0) {
        AuthDebugLog.status(path, data['status'] as int, operation);
        throw AccountException(
          data['status'] as int,
          operation,
          data['msg'] is String ? data['msg'] as String : null,
        );
      }
      rethrow;
    }
    final status = response['status'];
    if (status is! int) throw ApiDecodeException('账号接口响应缺少有效的 status');
    AuthDebugLog.status(path, status, operation);
    if (status != 0) {
      final msg = response['msg'];
      throw AccountException(status, operation, msg is String ? msg : null);
    }
    return response;
  }
}
