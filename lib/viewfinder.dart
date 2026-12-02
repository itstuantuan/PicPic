import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

import 'features/membership/membership_page.dart';
import 'pose_library.dart';
import 'poses.dart';
import 'shoot_session.dart';
import 'theme.dart';

class Viewfinder extends StatefulWidget {
  const Viewfinder({super.key, required this.demo, this.onLogout});
  final VoidCallback? onLogout;
  final bool demo;
  @override
  State<Viewfinder> createState() => _ViewfinderState();
}

class _ViewfinderState extends State<Viewfinder> {
  Pose pose = Pose.crouch;
  bool preview = false;
  static const centered = Offset(.5, .5);
  static const _thumbExtent = 74.0;
  Offset position = centered;
  double scale = 1;
  double startScale = 1;

  ShootSession? session;
  String? photo;
  bool working = false, mirrored = false, saved = false, grid = false;
  bool selfTimer = false, adjusting = false;
  double opacity = .56, angle = 0, startAngle = 0;
  int step = 0, countdown = 0;
  double zoom = 1;
  CameraController? zoomTarget;
  final carousel = ScrollController();

  @override
  void initState() {
    super.initState();
    if (!widget.demo) startCamera();
  }

  void startCamera() {
    session = ShootSession()..addListener(refresh);
  }

  void refresh() {
    final camera = session?.controller;
    if (camera != zoomTarget) {
      zoomTarget = camera;
      zoom = 1;
    }
    if (mounted) setState(() {});
  }

  void useDemo() {
    session?.removeListener(refresh);
    session?.dispose();
    setState(() => session = null);
  }

  @override
  void dispose() {
    carousel.dispose();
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

  Future<void> shoot() async {
    if (working) return;
    final camera = session?.controller;
    if (session != null && camera == null) return;
    setState(() => working = true);
    try {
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
      final file = await camera?.takePicture();
      if (mounted) {
        setState(() {
          photo = file?.path;
          preview = true;
          saved = false;
        });
      }
    } catch (_) {
      notice('拍摄失败，请重试');
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          countdown = 0;
        });
      }
    }
  }

  Future<void> save() async {
    if (working || saved || photo == null) return;
    setState(() => working = true);
    try {
      await Gal.putImage(photo!);
      if (mounted) setState(() => saved = true);
    } catch (_) {
      notice('保存失败，请检查相册权限后重试');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> setZoom(double level) async {
    final camera = session?.controller;
    if (camera == null || working) return;
    try {
      final max = await camera.getMaxZoomLevel();
      final min = await camera.getMinZoomLevel();
      await camera.setZoomLevel(level.clamp(min, max));
      if (mounted) setState(() => zoom = level);
    } catch (_) {}
  }

  Widget scene() {
    if (preview && photo != null) {
      return Image.file(File(photo!), fit: BoxFit.cover);
    }
    if (session == null) {
      return Image.asset('assets/street.jpg', fit: BoxFit.cover);
    }
    final camera = session!.controller;
    if (camera == null) return const ColoredBox(color: Color(0xff242321));
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final size = camera.value.previewSize!;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: portrait ? size.height : size.width,
          height: portrait ? size.width : size.height,
          child: CameraPreview(camera),
        ),
      ),
    );
  }

  void selectPose(Pose result) {
    setState(() {
      pose = result;
      step = 0;
      angle = 0;
      mirrored = false;
      scale = 1;
      position = centered;
    });
    revealPose();
  }

  void revealPose() {
    if (!carousel.hasClients) return;
    final target = Pose.values.indexOf(pose) * _thumbExtent - 120;
    carousel.animateTo(
      target.clamp(0, carousel.position.maxScrollExtent),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  Future<void> choosePose() async {
    final result = await Navigator.of(context).push<Pose>(
      MaterialPageRoute(builder: (context) => PoseLibraryPage(current: pose)),
    );
    if (result != null && mounted) selectPose(result);
  }

  Widget guideOverlay() => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final height = bounds.maxHeight;
      final h = (height * pose.heightFraction * scale).clamp(1.0, height);
      final w = (h * pose.aspectRatio).clamp(1.0, width);
      final dx = width - w, dy = height - h;
      return Stack(
        children: [
          Positioned(
            left: dx * position.dx,
            top: dy * position.dy,
            width: w,
            height: h,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) {
                startScale = scale;
                startAngle = angle;
              },
              onScaleUpdate: (d) => setState(() {
                angle = startAngle + d.rotation;
                scale = (startScale * d.scale).clamp(.55, 1.55);
                position = Offset(
                  dx <= 0
                      ? .5
                      : (position.dx + d.focalPointDelta.dx / dx).clamp(0, 1),
                  dy <= 0
                      ? .5
                      : (position.dy + d.focalPointDelta.dy / dy).clamp(0, 1),
                );
              }),
              child: Opacity(
                opacity: opacity,
                child: Transform.rotate(
                  angle: angle,
                  child: Transform.flip(
                    flipX: mirrored,
                    child: Image.asset(pose.asset, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          scene(),
          if (grid && !preview)
            const IgnorePointer(child: CustomPaint(painter: GridLines())),
          if (!preview) guideOverlay(),
          SafeArea(
            child: Stack(
              children: [
                Align(alignment: Alignment.topCenter, child: topControls()),
                if (countdown > 0)
                  Center(
                    child: Text(
                      '$countdown',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 76,
                        fontWeight: FontWeight.bold,
                        shadows: [Shadow(blurRadius: 10)],
                      ),
                    ),
                  ),
                if (!preview && session != null && session!.controller == null)
                  Center(child: cameraState()),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: preview ? previewActions() : shootControls(),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget topControls() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (preview)
          const _Pill(
            child: Text(
              '成片预览',
              style: TextStyle(color: Colors.white, fontSize: 14),
            ),
          )
        else ...[
          toolPill(),
          const SizedBox(height: 12),
          stepPill(),
          if (session == null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(startCamera),
              child: const Text(
                '示例取景 · 打开相机',
                style: TextStyle(
                  color: Colors.white,
                  shadows: [Shadow(blurRadius: 5)],
                ),
              ),
            ),
          ],
        ],
      ],
    ),
  );

  Widget toolPill() => _Pill(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Tool(
          icon: selfTimer ? Icons.timer_3 : Icons.timer_outlined,
          tooltip: selfTimer ? '关闭三秒自拍' : '三秒自拍',
          active: selfTimer,
          onTap: working ? null : () => setState(() => selfTimer = !selfTimer),
        ),
        _Tool(
          icon: Icons.grid_3x3,
          tooltip: '构图网格',
          active: grid,
          onTap: () => setState(() => grid = !grid),
        ),
        _Tool(
          icon: Icons.flip,
          tooltip: '镜像人偶',
          active: mirrored,
          onTap: () => setState(() => mirrored = !mirrored),
        ),
        if (enableGinMembership || appleSubscriptionsEnabled)
          _Tool(
            icon: Icons.card_membership,
            tooltip: appleSubscriptionsEnabled ? '会员订阅' : '会员联调',
            onTap: working
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => appleSubscriptionsEnabled
                          ? const AppleSubscriptionPage()
                          : const MembershipPage(),
                    ),
                  ),
          ),
        if (widget.onLogout != null)
          _Tool(
            icon: Icons.logout,
            tooltip: '退出登录',
            onTap: working ? null : widget.onLogout,
          ),
        if (session?.controller != null &&
            session!.cameras.map((c) => c.lensDirection).toSet().length > 1)
          _Tool(
            icon: Icons.cameraswitch_outlined,
            tooltip: '切换镜头',
            onTap: working ? null : session!.flip,
          ),
      ],
    ),
  );

  Widget stepPill() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => step = (step + 1) % pose.steps.length),
    child: _Pill(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Text(
              '${step + 1}',
              style: const TextStyle(
                color: Tone.text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              pose.steps[step],
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: Colors.white70, size: 20),
        ],
      ),
    ),
  );

  Widget cameraState() => session!.error == null
      ? const CircularProgressIndicator(color: Colors.white)
      : Card(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(session!.error!, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: session!.configure,
                  child: const Text('重试'),
                ),
                TextButton(onPressed: useDemo, child: const Text('体验示例取景')),
              ],
            ),
          ),
        );

  Widget previewActions() => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (photo != null) ...[
          FilledButton(
            onPressed: working || saved ? null : save,
            child: Text(saved ? '已保存' : '保存到相册'),
          ),
          const SizedBox(width: 12),
        ],
        FilledButton.tonal(
          onPressed: working ? null : () => setState(() => preview = false),
          child: const Text('返回取景'),
        ),
      ],
    ),
  );

  Widget shootControls() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (adjusting) ...[opacityPill(), const SizedBox(height: 10)],
        poseCarousel(),
        const SizedBox(height: 10),
        if (session?.controller != null) ...[
          zoomPill(),
          const SizedBox(height: 10),
        ],
        SizedBox(
          width: double.infinity,
          height: 84,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 24,
                child: _RoundButton(
                  tooltip: '人偶透明度',
                  active: adjusting,
                  icon: Icons.tune,
                  onTap: () => setState(() => adjusting = !adjusting),
                ),
              ),
              shutter(),
              Positioned(right: 24, child: poseButton()),
            ],
          ),
        ),
      ],
    ),
  );

  Widget opacityPill() => _Pill(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.opacity, color: Colors.white70, size: 18),
        SizedBox(
          width: 190,
          child: Slider(
            value: opacity,
            min: .2,
            max: .9,
            activeColor: Colors.white,
            inactiveColor: Colors.white24,
            onChanged: (v) => setState(() => opacity = v),
          ),
        ),
      ],
    ),
  );

  Widget poseCarousel() => Container(
    height: 118,
    margin: const EdgeInsets.symmetric(horizontal: 14),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    decoration: BoxDecoration(
      color: Tone.veil,
      borderRadius: BorderRadius.circular(26),
    ),
    child: ListView.builder(
      controller: carousel,
      scrollDirection: Axis.horizontal,
      itemExtent: _thumbExtent,
      itemCount: Pose.values.length,
      itemBuilder: (context, index) {
        final p = Pose.values[index];
        final selected = p == pose;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => selectPose(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Tone.veilSoft,
                      borderRadius: BorderRadius.circular(16),
                      border: selected
                          ? Border.all(color: Tone.veilEdge, width: 2)
                          : null,
                    ),
                    child: Image.asset(
                      p.asset,
                      cacheWidth: 180,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: selected ? Colors.white : Colors.white60,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget zoomPill() => _Pill(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final level in const [1.0, 2.0, 4.0])
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setZoom(level),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Text(
                zoom == level ? '${level.toInt()}x' : '${level.toInt()}',
                style: TextStyle(
                  fontSize: 13,
                  color: zoom == level ? Colors.white : Colors.white60,
                  fontWeight: zoom == level ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget shutter() => Semantics(
    button: true,
    label: session == null ? '模拟拍照' : '拍照',
    child: GestureDetector(
      onTap: working ? null : shoot,
      child: Container(
        width: 76,
        height: 76,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
        ),
        child: AnimatedScale(
          scale: working ? .78 : 1,
          duration: const Duration(milliseconds: 150),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    ),
  );

  Widget poseButton() => Container(
    width: 54,
    height: 54,
    decoration: BoxDecoration(
      color: Tone.veil,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white24),
    ),
    child: IconButton(
      tooltip: '选择姿势',
      onPressed: choosePose,
      icon: Image.asset(
        pose.asset,
        height: 32,
        width: 32,
        cacheHeight: 128,
        fit: BoxFit.contain,
      ),
    ),
  );
}

/// 取景页统一的暖灰浮层胶囊。
class _Pill extends StatelessWidget {
  const _Pill({required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    decoration: const BoxDecoration(
      color: Tone.veil,
      borderRadius: BorderRadius.all(Radius.circular(26)),
    ),
    child: child,
  );
}

class _Tool extends StatelessWidget {
  const _Tool({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    iconSize: 21,
    style: active
        ? IconButton.styleFrom(backgroundColor: Colors.white24)
        : null,
    icon: Icon(icon, color: active ? Colors.white : Colors.white70),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    width: 50,
    height: 50,
    decoration: BoxDecoration(
      color: active ? Colors.white : Tone.veil,
      shape: BoxShape.circle,
    ),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 22,
      icon: Icon(icon, color: active ? Tone.text : Colors.white),
    ),
  );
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
