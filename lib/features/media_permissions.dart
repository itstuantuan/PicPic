import 'confirmation_dialog.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

const photoAlbum = 'ViiTorCam';

enum MediaAccess {
  camera('相机'),
  photos('相册');

  const MediaAccess(this.label);
  final String label;

  static MediaAccess? deniedBy(Object error) {
    if (error is GalException &&
        error.type == GalExceptionType.permissionDenied) {
      return photos;
    }
    if (error is PlatformException) {
      return switch (error.code) {
        'photo_access_denied' => photos,
        'camera_access_denied' => camera,
        _ => null,
      };
    }
    return null;
  }

  Future<void> guide(BuildContext context) async {
    const settings = MethodChannel('viitorcam/settings');
    final title = '前往设置开启$label权限？';
    final message = this == camera
        ? '使用相机实时取景，让你对照屏幕上的姿势轮廓调整动作并拍照。'
        : '使用相册选取姿势参考图，并将拍好的照片保存到「ViiTorCam」相册。';
    try {
      final open = defaultTargetPlatform == TargetPlatform.iOS
          ? await settings.invokeMethod<bool>('showPermissionAlert', {
              'title': title,
              'message': message,
            })
          : await showConfirmationDialog(
              context,
              title: title,
              message: message,
              confirmLabel: '去设置',
            );
      if (open != true || !context.mounted) return;
      if (await settings.invokeMethod<bool>('openAppSettings') == true) {
        return;
      }
    } on PlatformException {
      // The settings activity may be unavailable on this device.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请在系统设置中打开 ViiTorCam 的权限设置')),
      );
    }
  }
}

Future<bool> allowAlbumSave(BuildContext context) async {
  if (await Gal.requestPermission(toAlbum: true)) return true;
  if (context.mounted) await MediaAccess.photos.guide(context);
  return false;
}
