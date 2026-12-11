import 'package:viitor_cam/features/language_settings.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';

import 'camera_controls_test.dart' show CameraHarness;

import 'package:viitor_cam/features/cloud_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:viitor_cam/features/notebook.dart';
import 'package:viitor_cam/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:viitor_cam/features/camera.dart';
import 'package:viitor_cam/features/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryNotebook extends Notebook {
  @override
  Future<NotebookData> build() async =>
      const NotebookData('相册', {}, [], [], [], []);
  @override
  Future<void> use(String id) async {}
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
  testWidgets('首页点击时启动相机，取景页面接管同一会话', (tester) async {
    final previous = CameraPlatform.instance;
    final camera = CameraHarness();
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = previous);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
        child: const PicPic(demo: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(camera.openedDevices, isEmpty);
    await tester.tap(find.byTooltip('打开相机'));
    // Navigation hasn't built the destination yet.
    expect(find.byType(Viewfinder), findsNothing);
    expect(camera.openedDevices, ['rear']);
    await tester.pumpAndSettle();
    expect(find.byType(Viewfinder), findsOneWidget);
    expect(camera.openedDevices, ['rear']);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('打开相机'));
    await tester.pumpAndSettle();
    expect(camera.openedDevices, ['rear', 'rear']);
  });

  testWidgets('系统外观切换及拍照返回后状态栏对比度正确', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
        child: const PicPic(demo: true),
      ),
    );
    for (final brightness in Brightness.values) {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
      await tester.tap(find.byTooltip('打开相机'));
      await tester.pumpAndSettle();
      expect(
        find.image(AssetImage(Pose.formal.first.guideAsset!)),
        findsOneWidget,
      );
      expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
    }
  });

  testWidgets('从我的打开订阅覆盖底部导航，返回后恢复', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
      child: const PicPic(demo: true),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('升级会员'));
    await tester.pumpAndSettle();
    expect(find.text('会员权益与管理'), findsOneWidget);
    expect(find.byTooltip('打开相机'), findsNothing);
    expect(find.bySemanticsLabel('我的'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byTooltip('打开相机'), findsOneWidget);
    expect(find.bySemanticsLabel('升级会员'), findsOneWidget);
  });

  testWidgets('创作页进入修图和历史，未配置时阻止上传', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
        child: const PicPic(demo: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('创作'), findsNothing);
    expect(find.byTooltip('设置'), findsNothing);
    await tester.tap(find.bySemanticsLabel('我的'));
    await tester.pumpAndSettle();
    expect(find.text('创作'), findsNothing);
    final settings = find.text('账号信息');
    final profileViewport = find
        .ancestor(of: settings, matching: find.byType(Viewport))
        .first;
    expect(tester.getRect(profileViewport).bottom, 844);

    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    GoRouter.of(tester.element(settings)).go('/create');
    await tester.pumpAndSettle();
    await tester.tap(find.text('照片 Studio'));
    await tester.pumpAndSettle();
    for (final label in styles) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('云端服务尚未配置'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '上传并生成'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('生成历史'));
    await tester.pumpAndSettle();
    expect(find.text('云端服务尚未配置'), findsOneWidget);
  });
  testWidgets('切换语言后首页保留分类并更新横幅、卡片和导航', (tester) async {
    addTearDown(() => appLanguage.value = AppLanguage.simplified);
    await tester.pumpWidget(ProviderScope(
      overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
      child: const PicPic(demo: true),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('坐姿'));
    for (final (lang, title, category, card, tab) in [
      (AppLanguage.traditional,'探索姿勢','坐姿','台階小坐','姿勢'),
      (AppLanguage.english,'Discover poses','Seated','Sitting on the steps','Poses'),
      (AppLanguage.japanese,'ポーズを探す','座り姿','階段に腰掛けて','ポーズ'),
      (AppLanguage.korean,'포즈 둘러보기','앉은 포즈','계단에 걸터앉기','포즈'),
    ]) {
      appLanguage.value = lang;
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text(category), findsOneWidget);
      expect(find.text(card), findsOneWidget);
      expect(find.bySemanticsLabel(tab), findsOneWidget);
    }
    expect(find.text('우아한 계단 포즈'), findsOneWidget);
  });
  testWidgets('首页横幅仅展示，点击不会进入旧姿势详情', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
        child: const PicPic(demo: true),
      ),
    );
    await tester.pumpAndSettle();
    final banner = find.image(const AssetImage('assets/home_banner.png'));
    final filter = find.text('全部');
    final grid = find.byType(CustomScrollView);
    expect(tester.getRect(banner), const Rect.fromLTWH(23, 74, 344, 190));
    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    expect(find.text('试试这个姿势'), findsNothing);
    expect(find.bySemanticsLabel('本期热门姿势，楼梯优雅坐，试试这个姿势'), findsNothing);
    expect(find.text(Pose.formal.first.title), findsOneWidget);
    final beforeFilter = tester.getRect(filter);
    await tester.drag(grid, const Offset(0, -320));
    await tester.pumpAndSettle();
    final pinnedFilter = tester.getRect(filter);
    expect(pinnedFilter.top, lessThan(beforeFilter.top));
    expect(banner.hitTestable(), findsNothing);
    await tester.drag(grid, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getRect(filter), pinnedFilter);
    await tester.drag(grid, const Offset(0, 1500));
    await tester.pumpAndSettle();
    expect(tester.getRect(banner), const Rect.fromLTWH(23, 74, 344, 190));
    expect(tester.getRect(filter), beforeFilter);
  });
  testWidgets('从我的切回姿势首页并进入对应取景器', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWith(MemoryNotebook.new)],
        child: const PicPic(demo: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('姿势'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('姿势'));
    await tester.pumpAndSettle();
    final selected = Pose.formal.first;
    expect(find.byType(TextField), findsNothing);
    await tester.ensureVisible(find.text(selected.title).last);
    await tester.tap(find.text(selected.title).last);
    await tester.pumpAndSettle();
    expect(find.text(selected.steps.first), findsOneWidget);
    await tester.tap(find.text('试试这个姿势'));
    await tester.pumpAndSettle();
    expect(find.text(selected.tip), findsOneWidget);
    expect(find.image(AssetImage(selected.guideAsset!)), findsOneWidget);
  });
  testWidgets('姿势调整弹窗内可操作，点击外部只关闭弹窗', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: true)));
    await tester.tap(find.byTooltip('姿势调整'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('锁定'));
    await tester.pumpAndSettle();
    expect(find.text('解锁'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('模拟拍照'));
    await tester.pumpAndSettle();
    expect(find.text('透明度'), findsNothing);
    expect(find.text('保存照片'), findsNothing);
    expect(find.bySemanticsLabel('模拟拍照'), findsOneWidget);
  });

  testWidgets('点击指导切换步骤，只有比例按钮切换取景比例', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: true)));
    for (final step in List.generate(
      Pose.formal.first.steps.length * 2,
      (i) => Pose.formal.first.steps[i % Pose.formal.first.steps.length],
    )) {
      await tester.tap(find.text(step));
      await tester.pumpAndSettle();
    }
    expect(find.text(Pose.formal.first.steps.first), findsOneWidget);
    for (final ratio in ['2:3', '3:4', '1:1']) {
      final button = find.byTooltip('拍摄比例 $ratio');
      final scene = tester.getRect(
        find.image(const AssetImage('assets/camera/scene.png')),
      );
      await tester.tapAt(scene.centerLeft + const Offset(12, 0));
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('拍摄比例 9:16'), findsOneWidget);
    final scene = tester.getRect(
      find.image(const AssetImage('assets/camera/scene.png')),
    );
    expect(scene.contains(const Offset(1, 1)), isTrue);
    expect(scene.contains(const Offset(389, 843)), isTrue);
    await tester.tap(find.byTooltip('拍摄比例 9:16'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('拍摄比例 2:3'), findsOneWidget);
  });

  testWidgets('切换姿势和成片预览', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Viewfinder(demo: true, initial: Pose.crouch)),
    );
    final scene = tester.getRect(
      find.image(const AssetImage('assets/camera/scene.png')),
    );
    final viewCenter = scene.center - Offset(0, scene.width * 33 / 390 / 2);
    Finder guide(Pose pose) => find.descendant(
      of: find.byType(Opacity),
      matching: find.image(AssetImage(pose.guideAsset ?? pose.asset)),
    );
    expect(tester.getCenter(guide(Pose.crouch)), viewCenter);
    await tester.drag(guide(Pose.crouch), const Offset(40, 25));
    await tester.tap(find.byTooltip('选择姿势'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部姿势'));
    await tester.pumpAndSettle();
    final selected = Pose.formal.first;
    final stand = find.bySemanticsLabel(selected.title);
    await tester.scrollUntilVisible(
      stand.hitTestable(),
      180,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(stand);
    await tester.pumpAndSettle();
    expect(find.text(selected.tip), findsOneWidget);
    final canvas = tester.getRect(guide(selected));
    final factor = canvas.width / selected.guideSize!.width;
    final center = canvas.topLeft + selected.guideBounds!.center * factor;
    expect((center - viewCenter).distance, lessThan(.01));
    await tester.tap(find.bySemanticsLabel('模拟拍照'));
    await tester.pumpAndSettle();
    expect(find.text('成片预览'), findsNothing);
    expect(find.text('保存照片'), findsOneWidget);
    expect(guide(selected), findsNothing);
    await tester.tap(find.text('重新拍摄'));
    await tester.pumpAndSettle();
    expect(find.text(selected.tip), findsOneWidget);
  });
  testWidgets('可滚动选中带你走并查看下一步', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Viewfinder(demo: true)));
    await tester.tap(find.byTooltip('选择姿势'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部姿势'));
    await tester.pumpAndSettle();
    final grid = tester.getRect(find.byType(GridView));
    expect(grid, const Rect.fromLTWH(23, 275, 344, 356));
    expect(
      tester.getSize(find.bySemanticsLabel(Pose.formal.first.title)),
      const Size(70, 94),
    );
    final selected = Pose.formal.last;
    final last = find.bySemanticsLabel(selected.title);
    await tester.scrollUntilVisible(
      last.hitTestable(),
      180,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text(selected.tip), findsOneWidget);
    await tester.tap(find.text(selected.tip));
    await tester.pump();
    expect(find.text(selected.steps[1]), findsOneWidget);
  });
}
