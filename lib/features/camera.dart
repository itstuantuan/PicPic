import '../core/app_log.dart';

import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraPlatform, ImageFileFormat;
import 'package:gal/gal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../shoot_session.dart';
import 'catalog.dart';
import 'membership/paywall_entry.dart';
import 'media_permissions.dart';
import 'camera_controls.dart';
import 'filter_viewfinder.dart';
import 'live_guide.dart';
import 'photo_filters.dart';

class Viewfinder extends StatefulWidget {
  const Viewfinder({
    super.key,
    required this.demo,
    this.initial,
    this.acquireCamera,
    this.showFilterControls = false,
    this.onUse,
    this.onSaved,
  });
  final Pose? initial;
  final ShootSession Function()? acquireCamera;
  final ValueChanged<Pose>? onUse;
  final Future<void> Function(Pose, String)? onSaved;
  final bool demo;
  final bool showFilterControls;
  @override
  State<Viewfinder> createState() => _ViewfinderState();
}

enum _PhotoRatio {
  twoByThree('2:3', 3 / 2),
  threeByFour('3:4', 4 / 3),
  square('1:1', 1),
  nineBySixteen('9:16', 16 / 9);

  const _PhotoRatio(this.label, this.crop);
  final String label;
  final double crop;

  _PhotoRatio get next => values[(index + 1) % values.length];
}

enum _CameraPanel { none, poses, allPoses, adjustment, filters }

class _ViewfinderState extends State<Viewfinder> {
  late Pose pose = widget.initial ?? Pose.formal.first;
  bool preview = false;
  final allPoseScroll = ScrollController();
  _CameraPanel panel = _CameraPanel.none;
  bool poseLocked = false;
  double zoom = 1;
  static const demoScene = 'assets/camera/scene.png';
  var ratio = _PhotoRatio.twoByThree;
  double? get cropRatio => ratio.crop;
  static const showActionMatching = false;
  static const centered = Offset(.5, .5);
  Offset position = centered;
  double scale = 1;
  double startScale = 1;

  ShootSession? session;
  GlobalKey<LiveGuideState> guideKey = GlobalKey<LiveGuideState>();
  CameraController? guideCamera;
  String? photo;
  bool viewfinderFilterEnabled = false;
  PhotoFilter viewfinderFilter = PhotoFilter.original;
  late final Future<List<PhotoFilter>> filterCatalog = rootBundle
      .loadString('assets/filters/catalog.json')
      .then(PhotoFilter.parseCatalog);

  PhotoFilter? previewFilter;
  bool applyingFilter = false;
  PhotoFilter get captureFilter =>
      viewfinderFilterEnabled ? viewfinderFilter : PhotoFilter.original;
  bool filtering = false;
  bool working = false, mirrored = false, grid = false;
  double opacity = .50, angle = 0, startAngle = 0;
  int step = 0, countdown = 0;
  bool selfTimer = false, inGallery = false;
  @override
  void initState() {
    super.initState();
    if (!widget.demo) startCamera();
  }

  bool showingCameraGuide = false;

  Future<void> showCameraPermissionGuide() async {
    if (showingCameraGuide) return;
    showingCameraGuide = true;
    try {
      await MediaAccess.camera.guide(context);
    } finally {
      showingCameraGuide = false;
    }
  }

  void startCamera() {
    session = (widget.acquireCamera?.call() ?? ShootSession())
      ..addListener(refresh);
    guideCamera = session!.controller;
    zoom = session!.initialZoom;
    final current = session!;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await current.ready;
      if (mounted &&
          !working &&
          current.permissionDenied &&
          ModalRoute.of(context)?.isCurrent == true) {
        await showCameraPermissionGuide();
      }
    });
  }

  void refresh() {
    if (guideCamera != session?.controller) {
      guideKey = GlobalKey<LiveGuideState>();
      guideCamera = session?.controller;
      zoom = session?.initialZoom ?? 1;
    }

    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    allPoseScroll.dispose();
    session?.removeListener(refresh);
    session?.dispose();
    super.dispose();
  }

  void notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> toggleFlash() async {
    final camera = session?.controller;
    if (camera == null || working) return;
    setState(() => working = true);
    try {
      await camera.setFlashMode(
        camera.value.flashMode == FlashMode.always
            ? FlashMode.off
            : FlashMode.always,
      );
    } on CameraException {
      notice('当前镜头无法切换闪光灯');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> shoot() async {
    if (working) return;
    final camera = session?.controller;
    final current = session;
    if (current != null && camera == null) {
      setState(() => working = true);
      try {
        await current.ready;
        if (!mounted || session != current) return;
        if (current.permissionDenied) {
          await showCameraPermissionGuide();
        } else if (current.needsPermissionRequest) {
          current.configure(requestPermission: true);
          await current.ready;
        }
      } finally {
        if (mounted) setState(() => working = false);
      }
      return;
    }
    final preset = captureFilter;
    final sub = subscriptionsOf(context);
    setState(() => working = true);
    try {
      if (sub != null && (lockedPose(pose) || !preset.free)) {
        final active = await sub.readMembershipOnEntry();
        if (!mounted) return;
        if (active != true) {
          if (active == false) {
            setState(() {
              if (lockedPose(pose)) {
                pose = Pose.formal.first;
                step = 0;
                resetPose();
              }
              if (!preset.free) {
                viewfinderFilterEnabled = false;
                viewfinderFilter = PhotoFilter.original;
              }
              previewFilter = null;
            });
          }
          notice(active == null ? '暂时无法核验会员，请重试' : '会员已失效，已切回免费拍摄');
          return;
        }
      }
      if (selfTimer) {
        for (int seconds = 3; seconds > 0; seconds--) {
          setState(() => countdown = seconds);
          await Future<void>.delayed(const Duration(seconds: 1));
          if (!mounted ||
              camera != session?.controller ||
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed) {
            return;
          }
        }
      }
      await guideKey.currentState?.suspend();
      if (!mounted || camera != session?.controller) return;
      if (camera != null && Platform.isIOS) {
        // The Dart filter pipeline decodes JPEG. Unfiltered shots can start
        // and finish in the camera's native HEIF representation.
        await CameraPlatform.instance.setImageFileFormat(
          camera.cameraId,
          preset == PhotoFilter.original
              ? ImageFileFormat.heif
              : ImageFileFormat.jpeg,
        );
      }
      final file = await camera?.takePicture();
      if (file != null) AppLog.event('photo_captured');
      var result = file?.path;
      if ((preset != PhotoFilter.original ||
              (file != null && cropRatio != null)) &&
          mounted) {
        setState(() => filtering = true);
        try {
          result = await filteredPhoto(file?.path, preset, 1);
        } catch (e) {
          AppLog.error('capture_filter_failed', e);
          notice('照片处理失败，已保留原图');
        }
      }
      if (mounted) {
        setState(() {
          photo = result;
          preview = true;
          inGallery = false;
        });
      }
    } catch (e) {
      AppLog.error('capture_failed', e);
      notice('拍摄失败，请重试');
    } finally {
      if (mounted) {
        setState(() {
          working = filtering = false;
          countdown = 0;
        });
      }
    }
  }

  Future<void> save() async {
    if (working || photo == null) return;
    setState(() => working = true);
    try {
      if (!inGallery) {
        if (!await allowAlbumSave(context) || !mounted) return;
        await Gal.putImage(photo!, album: photoAlbum);
        inGallery = true;
      }
      await widget.onSaved?.call(pose, photo!);
      AppLog.event('photo_saved');
      if (mounted) {
        setState(() {
          preview = false;
          photo = null;
        });
      }
    } catch (e) {
      if (MediaAccess.deniedBy(e) case final access?) {
        if (mounted) await access.guide(context);
        return;
      }
      AppLog.error('save_failed', e);
      notice(inGallery ? '照片已存相册，更新拍摄记录失败，可重试' : '保存失败，请检查相册权限后重试');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<String?> filteredPhoto(
    String? original,
    PhotoFilter preset,
    double strength,
  ) async {
    final lut = preset.lut;
    if ((preset == PhotoFilter.original || strength == 0) &&
        cropRatio == null) {
      return original;
    }
    final data = lut == null
        ? null
        : await rootBundle.loadString('assets/filters/$lut.json');
    final sample = original == null ? await rootBundle.load(demoScene) : null;
    final temporary = await getTemporaryDirectory();
    final base = '${temporary.path}/picpic-${const Uuid().v4()}';
    final native = Platform.isIOS && original != null;
    Future<String> finish(String source, double? ratio) async {
      final output = await const MethodChannel('viitorcam/camera')
          .invokeMethod<String>('exportPhoto', {
            'source': source,
            'base': base,
            'ratio': ratio,
          });
      if (output == null) throw StateError('Missing exported photo');
      return output;
    }

    if (native && preset == PhotoFilter.original) {
      return finish(original, cropRatio);
    }
    final path = native ? '$base.png' : '$base.jpg';
    try {
      await renderFilteredPhoto(
        sourcePath: original,
        sample: sample?.buffer.asUint8List(
          sample.offsetInBytes,
          sample.lengthInBytes,
        ),
        outputPath: path,
        lutJson: data,
        recipe: preset.recipe,
        cropRatio: cropRatio,
        strength: strength,
      );
      return native ? await finish(path, null) : path;
    } finally {
      if (native && await File(path).exists()) await File(path).delete();
    }
  }

  Widget filterChoices(
    List<PhotoFilter> presets,
    PhotoFilter selected,
    ValueChanged<PhotoFilter>? onSelect,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final preset in presets)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: ChoiceChip(
              label: Text(preset.label),
              selected: selected == preset,
              onSelected: onSelect == null ? null : (_) => onSelect(preset),
            ),
          ),
      ],
    ),
  );

  Widget viewfinderFilterControls() => FutureBuilder<List<PhotoFilter>>(
    future: filterCatalog,
    builder: (context, snapshot) {
      final presets = snapshot.data;
      if (snapshot.hasError) return const Chip(label: Text('滤镜列表无法加载'));
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilterChip(
            label: Text(viewfinderFilterEnabled ? '关闭滤镜' : '开启滤镜'),
            selected: viewfinderFilterEnabled,
            avatar: const Icon(Icons.filter_vintage_outlined, size: 17),
            showCheckmark: false,
            onSelected: working || presets == null || presets.isEmpty
                ? null
                : (enabled) => setState(() {
                    previewFilter = null;
                    viewfinderFilterEnabled = enabled;
                    if (enabled && viewfinderFilter == PhotoFilter.original) {
                      viewfinderFilter = presets.firstWhere(
                        (p) => p.free,
                        orElse: () => PhotoFilter.original,
                      );
                    }
                  }),
          ),
          if (viewfinderFilterEnabled && presets != null)
            filterChoices(
              presets,
              previewFilter ?? viewfinderFilter,
              working
                  ? null
                  : (preset) => setState(() {
                      if (preset.free || subscriptionsOf(context) == null) {
                        previewFilter = null;
                        viewfinderFilter = preset;
                      } else {
                        previewFilter = preset;
                      }
                    }),
            ),
          if (previewFilter != null)
            TextButton(
              onPressed: () async {
                if (applyingFilter) return;
                applyingFilter = true;
                final preset = previewFilter!;
                final allowed = await enterPaywall(
                  context,
                  PaywallEntry.filter,
                );
                applyingFilter = false;
                if (!mounted || previewFilter != preset) return;
                setState(() {
                  if (allowed) viewfinderFilter = preset;
                  previewFilter = null;
                });
              },
              child: const Text('使用该滤镜'),
            ),
        ],
      );
    },
  );

  final previewFrame = GlobalKey();

  Future<void> focusAt(TapUpDetails tap) async {
    final camera = session?.controller;
    final frame = previewFrame.currentContext?.findRenderObject();
    if (working ||
        camera == null ||
        !camera.value.focusPointSupported ||
        frame is! RenderBox ||
        !frame.hasSize) {
      return;
    }
    // The full preview sits inside a cropped FittedBox. Convert the tap
    // through that transform before normalizing to camera coordinates.
    final point = frame.globalToLocal(tap.globalPosition);
    final target = Offset(
      (point.dx / frame.size.width).clamp(0, 1),
      (point.dy / frame.size.height).clamp(0, 1),
    );
    try {
      await camera.setFocusPoint(target);
    } on CameraException {
      if (mounted && camera == session?.controller) notice('当前镜头无法调整对焦点');
    }
  }

  Widget scene() {
    if (preview && photo != null) {
      return Image.file(File(photo!), fit: BoxFit.contain);
    }
    if (session == null) {
      return ClipRect(
        child: LayoutBuilder(
          builder: (context, bounds) => OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: bounds.maxHeight + bounds.maxWidth * (33 / 390),
            maxHeight: bounds.maxHeight + bounds.maxWidth * (33 / 390),
            child: Transform.scale(
              scale: zoom.clamp(1.0, 2.0),
              child: Image.asset(
                demoScene,
                width: bounds.maxWidth,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      );
    }
    final camera = session!.controller;
    if (camera == null) return const ColoredBox(color: Colors.black);
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final size = camera.value.previewSize!;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          key: previewFrame,
          width: portrait ? size.height : size.width,
          height: portrait ? size.width : size.height,
          child: CameraPreview(camera),
        ),
      ),
    );
  }

  void togglePanel(_CameraPanel value) => setState(() {
    previewFilter = null;
    panel = panel == value ? _CameraPanel.none : value;
  });

  void resetPose({bool resetScale = true}) {
    mirrored = false;
    angle = 0;
    if (resetScale) scale = 1;
    position = centered;
  }

  Future<void> selectPose(Pose result) async {
    if (lockedPose(result) &&
        subscriptionsOf(context) != null &&
        !await enterPaywall(context, PaywallEntry.pose)) {
      return;
    }
    if (!mounted) return;
    await guideKey.currentState?.suspend();
    if (!mounted) return;
    setState(() {
      widget.onUse?.call(result);
      pose = result;
      step = 0;
      poseLocked = false;
      resetPose(resetScale: false);
      panel = _CameraPanel.none;
    });
  }

  Future<void> changeZoom(double level) async {
    final camera = session?.controller;
    if (working || (session != null && camera == null)) return;
    if (camera == null) {
      if (level == .5) {
        notice('示例取景仅支持 1× 和 2×');
      } else {
        setState(() => zoom = level);
      }
      return;
    }
    if (!session!.usesVirtualCamera &&
        camera.description.lensDirection == CameraLensDirection.back) {
      if (level == .5 &&
          session!.cameras.any(
            (candidate) =>
                candidate.lensDirection == CameraLensDirection.back &&
                candidate.lensType == CameraLensType.ultraWide,
          )) {
        if (zoom != level) {
          session!.selectBackLens(CameraLensType.ultraWide, zoom: .5);
        }
        return;
      }
      if (level >= 1 &&
          camera.description.lensType == CameraLensType.ultraWide) {
        session!.selectBackLens(CameraLensType.wide, zoom: level);
        return;
      }
    }
    setState(() => working = true);
    try {
      final min = await camera.getMinZoomLevel();
      final max = await camera.getMaxZoomLevel();
      if (!mounted || camera != session?.controller) return;
      final nativeLevel = session!.nativeZoom(level);
      if (nativeLevel < min || nativeLevel > max) {
        notice('当前镜头不支持此焦距');
        return;
      }
      await camera.setZoomLevel(nativeLevel);
      if (mounted && camera == session?.controller) {
        session!.rememberZoom(level);
        setState(() => zoom = level);
      }
    } on CameraException {
      notice('当前镜头无法调整焦距');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Widget allPosesPanel() {
    final presets = Pose.selectable;
    return CameraGlass(
      radius: 20,
      blur: 4.55,
      child: SizedBox(
        height: 380,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: RawScrollbar(
            controller: allPoseScroll,
            thumbVisibility: true,
            thickness: 5,
            radius: const Radius.circular(8),
            crossAxisMargin: 4,
            thumbColor: cameraGlassTint,
            child: GridView.builder(
              controller: allPoseScroll,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 70 / 94,
              ),
              itemCount: presets.length,
              itemBuilder: (context, index) {
                final preset = presets[index];
                return Semantics(
                  button: true,
                  label: preset.title,
                  selected: pose.id == preset.id,
                  child: GestureDetector(
                    onTap: () => selectPose(preset),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColoredBox(
                        color: const Color(0xfff0ddd1),
                        child: preset.svg == null
                            ? Image.asset(
                                preset.asset,
                                fit: BoxFit.cover,
                                cacheWidth: 210,
                              )
                            : PoseImage(preset, thumbnail: true),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget poseOverlay() => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final height = bounds.maxHeight;
      final figure = pose.guideBounds;
      final aspect = figure == null
          ? pose.aspectRatio
          : figure.width / figure.height;
      final targetHeight =
          height * (figure == null ? pose.heightFraction : .66) * scale;
      final h = targetHeight.clamp(0.0, height).clamp(0.0, width / aspect);
      final w = h * aspect;
      final factor = figure == null ? 1.0 : h / figure.height;
      final dx = width - w, dy = height - h;
      return Stack(
        children: [
          Positioned(
            left: dx * position.dx,
            top:
                (dy * position.dy +
                        (pose == Pose.cameraBalance ? height * 10.5 / 585 : 0))
                    .clamp(0.0, dy),
            width: w,
            height: h,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: poseLocked
                  ? null
                  : (_) {
                      startScale = scale;
                      startAngle = angle;
                    },
              onScaleUpdate: poseLocked
                  ? null
                  : (d) => setState(() {
                      angle = startAngle + d.rotation;
                      scale = (startScale * d.scale).clamp(.55, 1.55);
                      position = Offset(
                        dx <= 0
                            ? .5
                            : (position.dx + d.focalPointDelta.dx / dx).clamp(
                                0,
                                1,
                              ),
                        dy <= 0
                            ? .5
                            : (position.dy + d.focalPointDelta.dy / dy).clamp(
                                0,
                                1,
                              ),
                      );
                    }),
              child: Opacity(
                opacity: opacity,
                child: Transform.rotate(
                  angle: angle,
                  child: Transform.flip(
                    flipX: mirrored,
                    child: pose.guideAsset == null
                        ? PoseImage(pose)
                        : Stack(
                            children: [
                              Positioned(
                                left: -figure!.left * factor,
                                top: -figure.top * factor,
                                width: pose.guideSize!.width * factor,
                                height: pose.guideSize!.height * factor,
                                child: Image.asset(
                                  pose.guideAsset!,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget toolbarButton(String label, Widget icon, VoidCallback? onPressed) =>
      IconButton(
        tooltip: label,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        visualDensity: VisualDensity.standard,
        style: IconButton.styleFrom(
          minimumSize: const Size(40, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        padding: EdgeInsets.zero,
        color: cameraPaper,
        onPressed: onPressed,
        icon: Opacity(opacity: onPressed == null ? .5 : 1, child: icon),
      );

  Widget toolbar() {
    final camera = session?.controller;
    final canFlip =
        session?.cameras.map((c) => c.lensDirection).toSet().length == 2;
    return Padding(
      padding: MediaQuery.sizeOf(context).width < 350
          ? const EdgeInsets.symmetric(horizontal: 6)
          : const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          CameraGlass(
            radius: 20,
            tint: const Color(0xcc242424),
            child: toolbarButton('返回', const CameraGlyph('close'), () {
              Navigator.maybePop(context);
            }),
          ),
          if (widget.showFilterControls)
            toolbarButton(
              '滤镜',
              Icon(
                viewfinderFilterEnabled
                    ? Icons.filter_vintage
                    : Icons.filter_vintage_outlined,
                size: 19,
              ),
              working ? null : () => togglePanel(_CameraPanel.filters),
            ),
          const Spacer(),
          CameraGlass(
            radius: 20,
            tint: const Color(0xcc242424),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  toolbarButton(
                    camera?.value.flashMode == FlashMode.always
                        ? '关闭闪光灯'
                        : '开启闪光灯',
                    camera?.value.flashMode == FlashMode.always
                        ? const Icon(Icons.flash_on_outlined)
                        : const CameraGlyph('flash'),
                    !working &&
                            camera?.description.lensDirection ==
                                CameraLensDirection.back
                        ? toggleFlash
                        : null,
                  ),
                  toolbarButton(
                    selfTimer ? '关闭三秒自拍' : '三秒自拍',
                    selfTimer
                        ? const Icon(Icons.timer_3_outlined)
                        : const CameraGlyph('clock'),
                    working
                        ? null
                        : () => setState(() => selfTimer = !selfTimer),
                  ),
                  toolbarButton(
                    '拍摄比例 ${ratio.label}',
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        const CameraGlyph('ratio'),
                        Text(
                          ratio.label,
                          style: const TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    working ? null : () => setState(() => ratio = ratio.next),
                  ),
                  toolbarButton(
                    '构图网格',
                    grid
                        ? const Icon(Icons.grid_on)
                        : const CameraGlyph('grid'),
                    () => setState(() => grid = !grid),
                  ),
                  toolbarButton(
                    session == null ? '打开相机' : '切换镜头',
                    const CameraGlyph('camera'),
                    working
                        ? null
                        : session == null
                        ? () => setState(startCamera)
                        : canFlip
                        ? session!.flip
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget focusControl() => CameraGlass(
    radius: 18,
    blur: 2,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (level, text) in [
          if (Theme.of(context).platform != TargetPlatform.iOS ||
              session?.hasUltraWide == true)
            (0.5, '0.5×'),
          (1.0, '1×'),
          (2.0, '2×'),
        ])
          Semantics(
            button: true,
            selected: zoom == level,
            child: InkWell(
              onTap: working ? null : () => changeZoom(level),
              child: SizedBox(
                width: 52,
                height: 36,
                child: Center(
                  child: Container(
                    width: 42,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: zoom == level ? cameraPaper : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        color: zoom == level
                            ? const Color(0xff020202)
                            : cameraPaper,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget guidance() => CameraGlass(
    radius: 19,
    blur: 10,
    border: true,
    child: InkWell(
      onTap: working
          ? null
          : () async {
              final selected = pose;
              if (lockedPose(selected) &&
                  subscriptionsOf(context) != null &&
                  !await enterPaywall(context, PaywallEntry.guide)) {
                return;
              }
              if (mounted && pose == selected) {
                setState(() => step = (step + 1) % pose.steps.length);
              }
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: 14,
            end: 10,
            top: 4,
            bottom: 4,
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 8,
                backgroundColor: cameraPaper,
                child: Text(
                  '${step + 1}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: cameraInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pose.steps[step],
                  style: const TextStyle(color: cameraPaper, fontSize: 14),
                ),
              ),
              const CameraGlyph('right'),
            ],
          ),
        ),
      ),
    ),
  );

  Widget quickPoses() {
    final presets = Pose.formal.take(4);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      padding: const EdgeInsetsDirectional.only(end: 23),
      child: Row(
        spacing: 10,
        children: [
          for (final preset in presets)
            Semantics(
              button: true,
              selected: pose.id == preset.id,
              label: preset.title,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: working ? null : () => selectPose(preset),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    preset.asset,
                    width: 70,
                    height: 94,
                    fit: BoxFit.contain,
                    cacheWidth: 210,
                  ),
                ),
              ),
            ),
          CameraGlass(
            radius: 8,
            child: InkWell(
              onTap: working ? null : () => togglePanel(_CameraPanel.allPoses),
              child: SizedBox(
                width: 70,
                height: 94,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/camera/all-poses.png',
                      color: cameraPaper,
                      width: 22,
                      height: 18,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '全部姿势',
                      style: TextStyle(color: cameraPaper, fontSize: 8),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget adjustmentPanel() {
    Widget action(String text, String glyph, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CameraGlyph(glyph),
            const SizedBox(width: 5),
            Text(
              text,
              style: const TextStyle(color: cameraPaper, fontSize: 13),
            ),
          ],
        ),
      ),
    );
    return CameraGlass(
      radius: 20,
      child: Container(
        height: 104,
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: action(
                    '翻转',
                    'flip',
                    () => setState(() => mirrored = !mirrored),
                  ),
                ),
                Expanded(
                  child: action(
                    '复位',
                    'reset',
                    () => setState(() {
                      resetPose();
                      opacity = .50;
                    }),
                  ),
                ),
                Expanded(
                  child: action(
                    poseLocked ? '解锁' : '锁定',
                    'lock',
                    () => setState(() => poseLocked = !poseLocked),
                  ),
                ),
              ],
            ),
            const Divider(color: Colors.white24, height: 17),
            Row(
              children: [
                const Text(
                  '透明度',
                  style: TextStyle(color: cameraPaper, fontSize: 13),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      activeTrackColor: cameraPaper,
                      inactiveTrackColor: cameraGlassTint,
                      thumbColor: cameraPaper,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 9,
                      ),
                    ),
                    child: Slider(
                      value: opacity,
                      semanticFormatterCallback: (value) =>
                          '透明度 ${(value * 100).round()}%',
                      onChanged: (value) => setState(() => opacity = value),
                    ),
                  ),
                ),
                Text(
                  '${(opacity * 100).round()}%',
                  style: const TextStyle(color: cameraPaper, fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget viewport({
    bool immersive = false,
    double topInset = 0,
    double bottomInset = 0,
  }) {
    final framed = GestureDetector(
      onTapUp: session?.controller == null ? null : focusAt,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FilterViewfinder(
            filter: previewFilter ?? captureFilter,
            onUnavailable: () => notice('实时滤镜暂不可用，拍摄后会应用滤镜'),
            child: scene(),
          ),
          if (grid)
            const IgnorePointer(child: CustomPaint(painter: GridLines())),
          if (ratio == _PhotoRatio.twoByThree ||
              ratio == _PhotoRatio.nineBySixteen ||
              panel != _CameraPanel.none)
            poseOverlay(),
        ],
      ),
    );
    final aspect = cropRatio;
    final displayAspect =
        MediaQuery.orientationOf(context) == Orientation.portrait
        ? (aspect == null ? null : 1 / aspect)
        : aspect;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (displayAspect == null || immersive)
            framed
          else
            Center(
              child: AspectRatio(aspectRatio: displayAspect, child: framed),
            ),
          Positioned(
            top: immersive ? topInset + 78 : 16,
            left: 23,
            right: 23,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                guidance(),
                if (showActionMatching &&
                    session?.controller != null &&
                    pose.supportsGuidance)
                  LiveGuide(
                    key: guideKey,
                    camera: session!.controller!,
                    references: Pose.duoRigs[pose.id] ?? [Pose.rigs[pose.id]!],
                    aspect: pose.aspectRatio,
                    flip: mirrored,
                    angle: angle,
                  ),
              ],
            ),
          ),
          Positioned(
            bottom: immersive ? bottomInset + 122 : 16,
            left: 0,
            right: 0,
            child: Center(child: focusControl()),
          ),
          if (panel == _CameraPanel.poses)
            Positioned(
              bottom: immersive ? bottomInset + 175 : 69,
              left: 0,
              right: 0,
              child: quickPoses(),
            ),
          if (panel == _CameraPanel.allPoses) ...[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => togglePanel(_CameraPanel.allPoses),
              ),
            ),
            Positioned(
              top: immersive ? topInset + 124 : 62,
              bottom: immersive ? bottomInset + 167 : 61,
              left: 23,
              right: 23,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: allPosesPanel(),
              ),
            ),
          ],
          if (panel == _CameraPanel.adjustment)
            Positioned(
              bottom: immersive ? bottomInset + 174 : 68,
              left: 23,
              right: 23,
              child: TapRegion(
                behavior: HitTestBehavior.opaque,
                consumeOutsideTaps: true,
                onTapOutside: (_) => setState(() => panel = _CameraPanel.none),
                child: adjustmentPanel(),
              ),
            ),
          if (panel == _CameraPanel.filters)
            Positioned(
              bottom: immersive ? bottomInset + 174 : 68,
              left: 23,
              right: 23,
              child: CameraGlass(
                radius: 20,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      viewfinderFilterControls(),
                      if (viewfinderFilterEnabled &&
                          !FilterViewfinder.supported)
                        const Text(
                          '此设备在拍摄后应用滤镜',
                          style: TextStyle(color: cameraPaper),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (countdown > 0 || filtering)
            Center(
              child: Text(
                filtering ? '正在处理照片…' : '$countdown',
                style: TextStyle(
                  fontSize: filtering ? 17 : 72,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  shadows: const [Shadow(blurRadius: 8)],
                ),
              ),
            ),
          if (session?.error != null &&
              !session!.permissionDenied &&
              session?.controller == null)
            Center(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: cameraPaper),
                onPressed: session!.configure,
                child: const Text('相机不可用，点击重试'),
              ),
            ),
        ],
      ),
    );
  }

  Widget captureControls() => SizedBox(
    height: MediaQuery.orientationOf(context) == Orientation.landscape
        ? 76
        : 106,
    child: Center(
      child: SizedBox(
        width: 390,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 42),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CameraAction(
                '姿势调整',
                'adjust',
                onTap: working
                    ? null
                    : () => togglePanel(_CameraPanel.adjustment),
                active: panel == _CameraPanel.adjustment,
              ),
              Semantics(
                button: true,
                label: session == null ? '模拟拍照' : '拍照',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: working ? null : shoot,
                  child:
                      ratio == _PhotoRatio.nineBySixteen &&
                          MediaQuery.orientationOf(context) ==
                              Orientation.portrait
                      ? const ColorFiltered(
                          colorFilter: ColorFilter.mode(
                            cameraPaper,
                            BlendMode.srcIn,
                          ),
                          child: CameraGlyph('shutter'),
                        )
                      : const CameraGlyph('shutter'),
                ),
              ),
              CameraAction(
                '选择姿势',
                'pose',
                onTap: working
                    ? null
                    : () => togglePanel(
                        panel == _CameraPanel.allPoses
                            ? _CameraPanel.allPoses
                            : _CameraPanel.poses,
                      ),
                active: panel == _CameraPanel.poses,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget review() {
    const red = Color(0xffc44747);
    const label = TextStyle(
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w500,
    );
    final retake = working ? null : () => setState(() => preview = false);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xcc242424),
              ),
              child: toolbarButton('关闭预览', const CameraGlyph('close'), retake),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: photo != null
                ? SizedBox.expand(child: scene())
                : Center(
                    child: AspectRatio(
                      aspectRatio:
                          MediaQuery.orientationOf(context) ==
                              Orientation.portrait
                          ? 1 / cropRatio!
                          : cropRatio!,
                      child: scene(),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: red,
                    side: const BorderSide(color: red),
                    minimumSize: const Size.fromHeight(52),
                    shape: const StadiumBorder(),
                    textStyle: label,
                  ),
                  onPressed: retake,
                  child: const Text('重新拍摄'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: red,
                    foregroundColor: cameraPaper,
                    minimumSize: const Size.fromHeight(52),
                    shape: const StadiumBorder(),
                    textStyle: label,
                  ),
                  onPressed: working || photo == null ? null : save,
                  child: const Text('保存照片'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final padding = MediaQuery.paddingOf(context);
    final topInset = padding.top < 46 ? 46.0 : padding.top;
    final bottomInset = padding.bottom < 34 ? 34.0 : padding.bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xff020202),
        body: ratio == _PhotoRatio.nineBySixteen && !landscape && !preview
            ? Stack(
                fit: StackFit.expand,
                children: [
                  viewport(
                    immersive: true,
                    topInset: topInset,
                    bottomInset: bottomInset,
                  ),
                  Positioned(
                    top: topInset,
                    left: 0,
                    right: 0,
                    child: SizedBox(height: 73, child: toolbar()),
                  ),
                  Positioned(
                    bottom: bottomInset + 6,
                    left: 0,
                    right: 0,
                    child: captureControls(),
                  ),
                ],
              )
            : SafeArea(
                minimum: landscape
                    ? EdgeInsets.zero
                    : const EdgeInsets.only(top: 46, bottom: 34),
                child: preview
                    ? review()
                    : Column(
                        children: [
                          SizedBox(
                            height: landscape ? 48 : 73,
                            child: toolbar(),
                          ),
                          Expanded(
                            child: landscape
                                ? viewport()
                                : Align(
                                    alignment: ratio == _PhotoRatio.square
                                        ? Alignment.center
                                        : Alignment.topCenter,
                                    child: AspectRatio(
                                      aspectRatio: 1 / cropRatio!,
                                      child: viewport(),
                                    ),
                                  ),
                          ),
                          captureControls(),
                        ],
                      ),
              ),
      ),
    );
  }
}

class GridLines extends CustomPainter {
  const GridLines();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      canvas.drawLine(
        Offset(size.width * f, 0),
        Offset(size.width * f, size.height),
        pen,
      );
      canvas.drawLine(
        Offset(0, size.height * f),
        Offset(size.width, size.height * f),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(GridLines oldDelegate) => false;
}
