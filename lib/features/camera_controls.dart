import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const cameraPaper = Color(0xfffdf6ef);
const cameraInk = Color(0xff5a1423);
const cameraGlassTint = Color(0x66242424);

class CameraGlyph extends StatelessWidget {
  const CameraGlyph(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/camera/$name.svg',
    colorFilter: name == 'shutter'
        ? null
        : const ColorFilter.mode(cameraPaper, BlendMode.srcIn),
  );
}

class CameraGlass extends StatelessWidget {
  const CameraGlass({
    super.key,
    required this.child,
    required this.radius,
    this.blur = 2.4,
    this.border = false,
    this.tint = cameraGlassTint,
  });
  final Widget child;
  final double radius, blur;
  final bool border;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: corners,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            borderRadius: corners,
            border: border ? Border.all(color: Colors.white10) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

class CameraAction extends StatelessWidget {
  const CameraAction(
    this.label,
    this.glyph, {
    super.key,
    this.onTap,
    this.active = false,
  });
  final String label, glyph;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 70,
        height: 70,
        child: Column(
          children: [
            SizedBox(height: 44, child: Center(child: CameraGlyph(glyph))),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: cameraPaper,
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CameraPoseThumbnail extends StatelessWidget {
  const CameraPoseThumbnail({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    const crops = [
      (left: -11.05, top: -287.21, width: 169.43, height: 429.97),
      (left: -9.25, top: -180.33, width: 167.40, height: 424.84),
      (left: -88.42, top: -180.33, width: 167.40, height: 424.84),
      (left: -90.63, top: -287.21, width: 169.43, height: 429.97),
    ];
    final crop = crops[index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 70,
        height: 94,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: crop.left,
              top: crop.top,
              width: crop.width,
              height: crop.height,
              child: Image.asset(
                'assets/camera/pose-sheet.png',
                fit: BoxFit.fill,
              ),
            ),
            const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00f0ddd1), Color(0xfff0ddd1)],
                    stops: [.38, .71],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
