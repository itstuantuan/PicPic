import 'package:camera/camera.dart';
import 'package:camera_avfoundation/camera_avfoundation.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraPlatform, MediaSettings;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

class _MainZoomDevice extends CameraDescription {
  const _MainZoomDevice({
    required super.name,
    required super.lensDirection,
    required super.sensorOrientation,
    required this.mainZoom,
  });

  final double mainZoom;
}

class _FramedIOSCamera extends AVFoundationCamera {
  @override
  Future<int> createCameraWithSettings(
    CameraDescription device,
    MediaSettings? settings,
  ) async {
    final id = await super.createCameraWithSettings(device, settings);
    if (device is _MainZoomDevice) {
      // AVFoundation has configured the input, but initializeCamera hasn't
      // started its capture session yet.
      try {
        await setZoomLevel(id, device.mainZoom);
      } catch (_) {
        await dispose(id);
        rethrow;
      }
    }
    return id;
  }
}

void configureIOSCamera() {
  if (defaultTargetPlatform == TargetPlatform.iOS &&
      CameraPlatform.instance is AVFoundationCamera) {
    CameraPlatform.instance = _FramedIOSCamera();
  }
}

/// Orders device opens and releases when the app changes state or lens.
class ShootSession extends ChangeNotifier with WidgetsBindingObserver {
  CameraController? controller;
  List<CameraDescription> cameras = [];
  CameraLensDirection lens = CameraLensDirection.back;
  String? error;
  bool permissionDenied = false;
  bool needsPermissionRequest = false;
  Future<void> get ready => _queue;
  CameraLensType _lensType = CameraLensType.wide;
  double _requestedZoom = 1;
  double initialZoom = 1;
  double? _wideFactor;
  bool get usesVirtualCamera => _wideFactor != null;
  bool get hasUltraWide =>
      lens == CameraLensDirection.back &&
      (usesVirtualCamera ||
          cameras.any(
            (c) =>
                c.lensDirection == lens &&
                c.lensType == CameraLensType.ultraWide,
          ));

  // The virtual device starts at its widest field of view (native zoom 1).
  double nativeZoom(double level) =>
      level == .5 && usesVirtualCamera ? 1 : level * (_wideFactor ?? 1);

  CameraController _newController(CameraDescription device) => CameraController(
    device,
    ResolutionPreset.max,
    enableAudio: false,
    imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
        ? ImageFormatGroup.bgra8888
        : ImageFormatGroup.yuv420,
  );

  bool _closed = false;
  bool _paused = false;
  int _revision = 0;
  Future<void> _queue = Future.value();

  ShootSession() {
    WidgetsBinding.instance.addObserver(this);
    configure();
  }

  Future<Map<String, dynamic>?> _rearZoomDevice() async {
    try {
      return await const MethodChannel('viitorcam/camera')
          .invokeMapMethod<String, dynamic>('rearZoomDevice');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  void configure({bool active = true, bool requestPermission = false}) {
    final revision = ++_revision;
    _queue = _queue.then((_) async {
      if (revision != _revision) return;
      final old = controller;
      controller = null;
      if (old != null && !_closed) notifyListeners();
      await old?.dispose();
      if (!active || _closed || revision != _revision) return;
      CameraController? next;
      try {
        final status = await const OptionalMethodChannel('viitorcam/settings')
            .invokeMethod<String>('cameraPermissionStatus', {
              'request': requestPermission,
            });
        if (_closed || revision != _revision) return;
        permissionDenied = status == 'denied';
        needsPermissionRequest = status == 'undetermined' && !requestPermission;
        if (permissionDenied || needsPermissionRequest) {
          error = null;
          notifyListeners();
          return;
        }
        final useRearZoomDevice =
            defaultTargetPlatform == TargetPlatform.iOS &&
            lens == CameraLensDirection.back;
        final rearInfo = useRearZoomDevice ? _rearZoomDevice() : null;
        cameras = await availableCameras();
        if (_closed || revision != _revision) return;
        if (cameras.isEmpty) throw CameraException('NoCamera', '');
        final facing = cameras.where((camera) => camera.lensDirection == lens);
        final wantedLens = _requestedZoom == .5
            ? CameraLensType.ultraWide
            : _lensType;
        final device = facing.firstWhere(
          (camera) => camera.lensType == wantedLens,
          orElse: () => facing.firstOrNull ?? cameras.first,
        );
        lens = device.lensDirection;
        _wideFactor = null;
        var level = 1.0;
        if (rearInfo != null && lens == CameraLensDirection.back) {
          try {
            final info = await rearInfo;
            if (_closed || revision != _revision) return;
            if (info != null) {
              final factor = (info['wideFactor'] as num).toDouble();
              if (!factor.isFinite || factor <= 1) {
                throw CameraException(
                  'ZoomRange',
                  'Invalid main lens zoom factor',
                );
              }
              next = _newController(
                _MainZoomDevice(
                  mainZoom: factor,
                  name: info['id'] as String,
                  lensDirection: lens,
                  sensorOrientation: device.sensorOrientation,
                ),
              );
              await next.initialize();
              _wideFactor = factor;
              level = _requestedZoom;
              if (level > 1 &&
                  nativeZoom(level) > await next.getMaxZoomLevel()) {
                level = 1;
              }
              // Publish the controller only after the initial framing is set.
              if (level != 1 || CameraPlatform.instance is! _FramedIOSCamera) {
                await next.setZoomLevel(nativeZoom(level));
              }
            }
          } on Exception catch (error) {
            if (error is CameraException &&
                error.code.startsWith('CameraAccess')) {
              rethrow;
            }
            await next?.dispose();
            next = null;
            _wideFactor = null;
          }
        }
        if (next == null) {
          if (_closed || revision != _revision) return;
          next = _newController(device);
          await next.initialize();
          if (device.lensType == CameraLensType.ultraWide) {
            level = .5;
          } else if (_requestedZoom > 1 &&
              await next.getMaxZoomLevel() >= _requestedZoom) {
            await next.setZoomLevel(_requestedZoom);
            level = _requestedZoom;
          }
        }
        if (_closed || revision != _revision) {
          await next.dispose();
          return;
        }
        initialZoom = level;
        controller = next;
        permissionDenied = false;
        error = null;
      } catch (e) {
        await next?.dispose();
        if (_closed || revision != _revision) return;
        permissionDenied =
            e is CameraException && e.code.startsWith('CameraAccess');
        error = permissionDenied ? '相机权限未开启，请在系统设置中允许访问。' : '当前设备的相机不可用';
      }
      if (!_closed) notifyListeners();
    });
  }

  void rememberZoom(double zoom) {
    _requestedZoom = zoom;
    if (usesVirtualCamera && zoom >= 1) _lensType = CameraLensType.wide;
  }

  void selectBackLens(CameraLensType type, {double zoom = 1}) {
    _lensType = type;
    _requestedZoom = zoom;
    configure();
  }

  void flip() {
    _lensType = CameraLensType.wide;
    _requestedZoom = 1;
    lens = lens == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    configure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_paused) {
      _paused = true;
      configure(active: false);
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      configure();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closed = true;
    configure(active: false);
    super.dispose();
  }
}
