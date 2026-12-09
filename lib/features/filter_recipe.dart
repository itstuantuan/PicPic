import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class FilterRecipe {
  FilterRecipe(Map<String, dynamic> data)
    : tint = _numbers(data['tint'] as List),
      saturation = (data['saturation'] as num).toDouble(),
      contrast = (data['contrast'] as num).toDouble(),
      fade = (data['fade'] as num).toDouble(),
      night = data['night'] == true,
      phone = _numbers(data['phone'] as List? ?? [0, 0, 0, 0]),
      pocket = _numbers(data['pocket'] as List? ?? [0, 0, 0]);

  static List<double> _numbers(List values) =>
      List.unmodifiable(values.cast<num>().map((value) => value.toDouble()));

  final List<double> tint, phone, pocket;
  final double saturation, contrast, fade;
  final bool night;

  // Moment's default grain slider value for these recipes.
  static const grain = .25;

  List<double> get shaderUniforms => [
    ...tint,
    saturation,
    contrast,
    fade,
    night ? 1 : 0,
    grain,
    ...phone,
    ...pocket,
  ];
}

void applyFilterRecipe(img.Image photo, FilterRecipe recipe, double strength) {
  final phone = recipe.phone;
  final pocket = recipe.pocket;
  final isPhone = phone[0] > 0;
  final isPocket = pocket[0] > 0;
  final radius = isPhone ? phone[0] / 1000 : 1 / 1000;
  final source = isPhone || isPocket ? photo.clone() : photo;
  final dx = radius * photo.width;
  final dy = radius * photo.height;
  final tint = _rgb(recipe.tint);
  final shadowTint = Float32x4(-.035, .027, .045, 0);
  final highlightTint = Float32x4(.065, .015, -.04, 0);
  final pocketTint = Float32x4(-.004, .003, .004, 0);
  final zero = Float32x4.zero();
  final one = Float32x4.splat(1);
  final darkLimit = Float32x4.splat(-.025);
  final brightLimit = Float32x4.splat(.025);

  Float32x4 sample(double x, double y) => _color(
    source.getPixelInterpolate(
      x.clamp(0, photo.width - 1),
      y.clamp(0, photo.height - 1),
    ),
  );

  for (final pixel in photo) {
    final x = pixel.x, y = pixel.y;
    final raw = _color(pixel);
    var base = raw;
    if (isPhone || isPocket) {
      final neighbors =
          (sample(x + dx, y.toDouble()) +
                  sample(x - dx, y.toDouble()) +
                  sample(x.toDouble(), y + dy) +
                  sample(x.toDouble(), y - dy))
              .scale(.25);
      base = isPhone
          ? raw.scale(.4) + neighbors.scale(.6)
          : (raw +
                    (raw - neighbors)
                        .scale(pocket[0])
                        .clamp(darkLimit, brightLimit))
                .clamp(zero, one);
    }
    final lum = base.x * .299 + base.y * .587 + base.z * .114;
    var color =
        (Float32x4.splat(lum * (1 - recipe.saturation)) +
            base.scale(recipe.saturation)) *
        tint;
    color =
        color.scale(recipe.contrast) +
        Float32x4.splat(.5 * (1 - recipe.contrast));
    final u = (x + .5) / photo.width, v = (y + .5) / photo.height;
    if (isPocket) {
      final darkness = 1 - lum;
      color +=
          Float32x4.splat(
            pocket[2] * darkness * darkness * darkness -
                pocket[1] * _smooth(.55, 1, lum),
          ) +
          pocketTint.scale(1 - _smooth(.1, .5, lum));
    } else {
      color = color.scale(1 - recipe.fade * 1.5) + Float32x4.splat(recipe.fade);
      if (isPhone) {
        color = (color - Float32x4.splat(phone[1] * .5))
            .scale(1 / (1 - phone[1] * 1.5))
            .clamp(zero, one);
        final nx = (u * 1000).floor(),
            ny = (v * 1000 * photo.height / photo.width).floor();
        final mono = (_hash(nx + 19, ny + 19) - .5) * phone[2];
        final chroma = Float32x4(
          _hash(nx + 37, ny + 11) - .5,
          _hash(nx + 13, ny + 59) - .5,
          _hash(nx + 79, ny + 23) - .5,
          0,
        );
        color += (Float32x4.splat(mono) + chroma.scale(phone[3])).scale(
          1 - _smooth(.05, .65, lum),
        );
      } else {
        if (recipe.night) {
          color +=
              shadowTint.scale(1 - _smooth(.1, .65, lum)) +
              highlightTint.scale(_smooth(.45, 1, lum));
        }
        final vx = u - .5, vy = (v - .5) * .85;
        color = color.scale(
          1 - .16 * _smooth(.3, .78, math.sqrt(vx * vx + vy * vy)),
        );
      }
    }
    color += Float32x4.splat((_hash(x, y) - .5) * FilterRecipe.grain * .12);
    final result = (raw.scale(1 - strength) + color.scale(strength))
        .clamp(zero, one)
        .scale(255);
    pixel.setRgb(result.x.round(), result.y.round(), result.z.round());
  }
}

Float32x4 _rgb(List<double> rgb) => Float32x4(rgb[0], rgb[1], rgb[2], 0);
Float32x4 _color(img.Color c) => Float32x4(c.r / 255, c.g / 255, c.b / 255, 0);
double _smooth(double low, double high, double value) {
  final t = ((value - low) / (high - low)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _hash(int x, int y) {
  final value = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
  return value - value.floor();
}
