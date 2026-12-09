import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/device_uuid.dart';
import 'client_log_gateway.dart';
import 'config/app_env.dart';

abstract final class ClientAnalytics {
  static const _key = String.fromEnvironment('CLIENT_LOG_SIGNATURE_KEY');
  static bool get _enabled =>
      _key.isNotEmpty && (Platform.isIOS || Platform.isAndroid);
  static String get _platform => Platform.isIOS ? 'ios' : 'android';
  static String? userId;
  static AppLifecycleListener? _listener;
  static final _deviceId = _readDeviceId();

  static Future<String?> _readDeviceId() async {
    try {
      return await readDeviceUuid(_platform);
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  static void start() {
    if (!_enabled || _listener != null) return;
    final foreground = Stopwatch();
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      foreground.start();
    }
    _listener = AppLifecycleListener(
      onResume: () {
        foreground
          ..reset()
          ..start();
        unawaited(send('app_state', {'state': 'foreground'}));
      },
      onPause: () {
        foreground.stop();
        unawaited(
          send('app_state', {
            'state': 'background',
            'foreground_sec': foreground.elapsed.inSeconds,
          }),
        );
      },
      onDetach: () => unawaited(send('app_state', {'state': 'terminate'})),
    );
    unawaited(
      recordLaunch(platform: _platform, device: _deviceId, report: send),
    );
  }

  @visibleForTesting
  static Future<void> recordLaunch({
    required String platform,
    required Future<String?> device,
    required Future<void> Function(String, Map<String, Object?>) report,
  }) async {
    final now = DateTime.now().toUtc();
    final common = {'device_id': ?await device};
    int? lastActive;
    try {
      final prefs = await SharedPreferences.getInstance();
      lastActive = prefs.getInt('analytics.lastActiveMs');
      if (lastActive == null) {
        unawaited(
          report('user_first_open', {
            ...common,
            'first_open_time': now.toIso8601String(),
            'is_reinstall': false,
          }),
        );
      }
      await prefs.setInt('analytics.lastActiveMs', now.millisecondsSinceEpoch);
    } on Exception catch (e) {
      developer.log(
        'Launch storage unavailable (${e.runtimeType})',
        name: 'viitorcam.analytics',
      );
    }
    await report('session_start', {
      ...common,
      'launch_type': platform == 'ios' ? 'iOS' : 'Android',
      if (lastActive != null)
        'days_since_last_active': now
            .difference(DateTime.fromMillisecondsSinceEpoch(lastActive))
            .inDays,
    });
  }

  static Future<void> send(
    String name, [
    Map<String, Object?> properties = const {},
  ]) async {
    if (!_enabled || name.isEmpty) return;
    final uid = userId;
    try {
      final info = await PackageInfo.fromPlatform();
      final response = await ClientLogGateway.post(
        platform: _platform,
        key: _key,
        name: name,
        properties: properties,
        env: AppEnv.name == 'production' ? 'prod' : 'test',
        bundleId: info.packageName,
        version: info.version,
        build: info.buildNumber,
        osVersion: Platform.operatingSystemVersion,
        deviceId: await _deviceId,
        userId: uid,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        developer.log(
          'Event rejected (HTTP ${response.statusCode})',
          name: 'viitorcam.analytics',
        );
      }
    } on Exception catch (error) {
      developer.log(
        'Event upload failed (${error.runtimeType})',
        name: 'viitorcam.analytics',
      );
    }
  }
}
