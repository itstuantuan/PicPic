import 'package:viitor_cam/features/media_permissions.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/camera.dart';
import 'package:viitor_cam/features/catalog.dart';

class CameraHarness extends CameraPlatform {
  bool hasUltraWide = false;
  final errors = StreamController<CameraErrorEvent>.broadcast();
  final flash = <FlashMode>[];
  final openedDevices = <String>[];
  final zoomLevels = <double>[];
  @override
  Future<double> getMinZoomLevel(int cameraId) async => 1;
  @override
  Future<double> getMaxZoomLevel(int cameraId) async => 12;
  @override
  Future<void> setZoomLevel(int cameraId, double zoom) async =>
      zoomLevels.add(zoom);
  @override
  Future<List<CameraDescription>> availableCameras() async => [
    const CameraDescription(
      name: 'rear',
      lensType: CameraLensType.wide,
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
    if (hasUltraWide)
      const CameraDescription(
        name: 'ultra',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
        lensType: CameraLensType.ultraWide,
      ),
  ];
  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    openedDevices.add(cameraDescription.name);
    return openedDevices.length;
  }

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => errors.stream;
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          640,
          480,
          ExposureMode.auto,
          true,
          FocusMode.auto,
          true,
        ),
      );
  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}
  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();
  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async =>
      flash.add(mode);
  @override
  Future<XFile> takePicture(int cameraId) async =>
      XFile(File('assets/street.jpg').absolute.path);
  @override
  Future<void> dispose(int cameraId) async {}
}

class DeniedCamera extends CameraHarness {
  @override
  Future<List<CameraDescription>> availableCameras() async =>
      throw CameraException('CameraAccessDenied', 'Denied');
}

Future<void> openFilters(WidgetTester tester) async {
  await tester.tap(find.byTooltip('滤镜'));
  await tester.pumpAndSettle();
  final toggle = find.widgetWithText(FilterChip, '开启滤镜');
  await tester.runAsync(() async {
    final timeout = Stopwatch()..start();
    while (tester.widget<FilterChip>(toggle).onSelected == null) {
      if (timeout.elapsed > const Duration(seconds: 5)) {
        fail('滤镜目录未加载完成');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester) async {
  final saveButton = find.text('保存照片');
  await tester.runAsync(() async {
    await tester.tap(find.bySemanticsLabel('拍照'));
    final timeout = Stopwatch()..start();
    do {
      await tester.pump(const Duration(milliseconds: 50));
      if (saveButton.evaluate().isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    } while (timeout.elapsed < const Duration(seconds: 5));
  });
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const settings = MethodChannel('viitorcam/settings');
    messenger.setMockMethodCallHandler(
      settings,
      (call) async =>
          call.method == 'cameraPermissionStatus' ? 'granted' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(settings, null));
  });
  setUp(() => rootBundle.evict('assets/filters/catalog.json'));

  testWidgets('iOS 相机和相册拒绝后显示原生引导，仅确认后打开设置', (tester) async {
    const channel = MethodChannel('viitorcam/settings');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    var confirm = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return confirm;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    await MediaAccess.camera.guide(context);
    expect(calls.single.method, 'showPermissionAlert');
    expect(calls.single.arguments['message'], contains('实时取景'));
    calls.clear();
    confirm = true;
    await MediaAccess.photos.guide(context);
    expect(calls.map((c) => c.method), [
      'showPermissionAlert',
      'openAppSettings',
    ]);
    expect(calls.first.arguments['message'], contains('姿势参考图'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('首次进入等点击快门才申请相机权限', (tester) async {
    final original = CameraPlatform.instance;
    final camera = CameraHarness();
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = original);
    const channel = MethodChannel('viitorcam/settings');
    final requests = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'cameraPermissionStatus');
      requests.add(call.arguments['request'] as bool);
      return 'undetermined';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: false)));
    await tester.pumpAndSettle();
    expect(requests, [false]);
    expect(camera.openedDevices, isEmpty);
    expect(find.text('权限设置'), findsNothing);
    await tester.tap(find.bySemanticsLabel('拍照'));
    await tester.pumpAndSettle();
    expect(requests, [false, true]);
    expect(camera.openedDevices, ['rear']);
  });

  testWidgets('相机被拒绝时提示去设置，取消后可再次打开引导', (tester) async {
    final original = CameraPlatform.instance;
    CameraPlatform.instance = DeniedCamera();
    addTearDown(() => CameraPlatform.instance = original);
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: false)));
    await tester.pumpAndSettle();
    expect(find.text('权限设置'), findsNothing);
    expect(find.text('前往设置开启相机权限？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('拍照'));
    await tester.pumpAndSettle();
    expect(find.text('前往设置开启相机权限？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('前往设置开启相机权限？'), findsNothing);
    await tester.tap(find.bySemanticsLabel('拍照'));
    await tester.pumpAndSettle();
    expect(find.text('前往设置开启相机权限？'), findsOneWidget);
  });

  testWidgets('iOS 预览默认 1×，切换 0.5× 和 2× 复用同一镜头会话', (tester) async {
    final original = CameraPlatform.instance;
    final harness = CameraHarness()..hasUltraWide = true;
    CameraPlatform.instance = harness;
    addTearDown(() => CameraPlatform.instance = original);
    const channel = MethodChannel('viitorcam/camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'id': 'dual-wide', 'wideFactor': 2.0},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: false)));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(harness.openedDevices, ['dual-wide']);
    expect(harness.zoomLevels, [2]);
    for (final label in ['0.5×', '2×', '0.5×', '1×']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(harness.openedDevices, ['dual-wide']);
    expect(harness.zoomLevels, [2, 1, 4, 1, 2]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 单后摄只显示可用的主摄倍率', (tester) async {
    final original = CameraPlatform.instance;
    final harness = CameraHarness();
    CameraPlatform.instance = harness;
    addTearDown(() => CameraPlatform.instance = original);
    const channel = MethodChannel('viitorcam/camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: false)));
    await tester.pumpAndSettle();
    expect(find.text('0.5×'), findsNothing);
    await tester.tap(find.text('2×'));
    await tester.pumpAndSettle();
    expect(harness.openedDevices, ['rear']);
    expect(harness.zoomLevels, [2]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('后置镜头切换闪光，拍摄后可重新拍摄和保存', (tester) async {
    final original = CameraPlatform.instance;
    final harness = CameraHarness();
    CameraPlatform.instance = harness;
    addTearDown(() => CameraPlatform.instance = original);
    final poseId = Pose.crouch.id;
    final previousRig = Pose.rigs[poseId];
    Pose.rigs[poseId] = {};
    addTearDown(() {
      if (previousRig == null) {
        Pose.rigs.remove(poseId);
      } else {
        Pose.rigs[poseId] = previousRig;
      }
    });
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('开启闪光灯'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭闪光灯'));
    await tester.pumpAndSettle();
    expect(harness.flash, [FlashMode.always, FlashMode.off]);
    expect(find.byTooltip('滤镜'), findsNothing);
    expect(find.text('分享原片'), findsNothing);
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final temporary = Directory.systemTemp.createTempSync(
      'picpic-capture-test',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => temporary.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      temporary.deleteSync(recursive: true);
    });
    await capture(tester);
    expect(find.text('分享原片'), findsNothing);
    expect(find.text('滤镜'), findsNothing);
    expect(find.text('保存照片'), findsOneWidget);
    const gallery = MethodChannel('gal');
    const settings = MethodChannel('viitorcam/settings');
    var allowed = false;
    var openedSettings = false;
    String? album;
    messenger.setMockMethodCallHandler(settings, (call) async {
      openedSettings = call.method == 'openAppSettings';
      return true;
    });
    messenger.setMockMethodCallHandler(gallery, (call) async {
      if (call.method == 'requestPermission') return allowed;
      if (call.method == 'putImage') album = call.arguments['album'] as String;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(settings, null);
      messenger.setMockMethodCallHandler(gallery, null);
    });
    await tester.tap(find.text('保存照片'));
    await tester.pumpAndSettle();
    expect(find.text('前往设置开启相册权限？'), findsOneWidget);
    await tester.tap(find.text('去设置'));
    await tester.pumpAndSettle();
    expect(openedSettings, isTrue);
    expect(album, isNull);
    allowed = true;
    await tester.tap(find.text('保存照片'));
    await tester.pumpAndSettle();
    expect(album, 'ViiTorCam');
    expect(find.text('保存照片'), findsNothing);
    expect(find.bySemanticsLabel('拍照'), findsOneWidget);
  });
  testWidgets('取景时选中的滤镜应用到待保存的照片', (tester) async {
    final original = CameraPlatform.instance;
    CameraPlatform.instance = CameraHarness();
    addTearDown(() => CameraPlatform.instance = original);
    final temporary = Directory.systemTemp.createTempSync('picpic-filter-test');
    addTearDown(() => temporary.deleteSync(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => temporary.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Viewfinder(demo: false, showFilterControls: true),
      ),
    );
    await tester.pumpAndSettle();
    await openFilters(tester);
    final preset = find.text('iPhone 5 / 5s · 模拟');
    await tester.ensureVisible(preset);
    await tester.pumpAndSettle();
    await tester.tap(preset);
    await tester.pumpAndSettle();

    await capture(tester);
    final image = tester.widget<Image>(
      find.byWidgetPredicate((w) => w is Image && w.image is FileImage),
    );
    expect(image.fit, BoxFit.contain);
    final file = (image.image as FileImage).file;
    expect(file.path, startsWith(temporary.path));
    expect(file.lengthSync(), greaterThan(0));
  });
}
