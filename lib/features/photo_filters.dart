import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'filter_recipe.dart';

class PhotoFilter {
  const PhotoFilter._(this.label, this.lut, [this.recipe, this.free = true]);

  static const original = PhotoFilter._('原图', null);

  static List<PhotoFilter> parseCatalog(String source) {
    final entries = jsonDecode(source) as List<dynamic>;
    return List.unmodifiable(
      entries.cast<Map<String, dynamic>>().map(
        (entry) => PhotoFilter._(
          entry['label'] as String,
          entry['lut'] as String?,
          entry['recipe'] is Map<String, dynamic>
              ? FilterRecipe(entry['recipe'] as Map<String, dynamic>)
              : null,
          entry['free'] == true,
        ),
      ),
    );
  }

  final bool free;
  final String label;
  final String? lut;
  final FilterRecipe? recipe;
}

Future<void> renderFilteredPhoto({
  required String? sourcePath,
  required Uint8List? sample,
  required String outputPath,
  required String? lutJson,
  FilterRecipe? recipe,
  double? cropRatio,
  required double strength,
}) => Isolate.run(
  () => writeFilteredPhoto(
    sourcePath: sourcePath,
    sample: sample,
    outputPath: outputPath,
    lutJson: lutJson,
    recipe: recipe,
    cropRatio: cropRatio,
    strength: strength,
  ),
);

void writeFilteredPhoto({
  required String? sourcePath,
  required Uint8List? sample,
  required String outputPath,
  required String? lutJson,
  FilterRecipe? recipe,
  double? cropRatio,
  required double strength,
}) {
  final bytes = sourcePath == null
      ? sample!
      : File(sourcePath).readAsBytesSync();
  final png = outputPath.endsWith('.png');
  if (!png && (strength == 0 || (recipe == null && lutJson == null))) {
    final info = img.JpegDecoder().startDecode(bytes);
    if (info != null) {
      final longSide = info.width > info.height ? info.width : info.height;
      final shortSide = info.width > info.height ? info.height : info.width;
      if (cropRatio == null || (shortSide * cropRatio).round() == longSide) {
        File(outputPath).writeAsBytesSync(bytes);
        return;
      }
    }
  }
  final decoded = img.decodeJpg(bytes);
  if (decoded == null) throw const FormatException('Invalid camera JPEG');
  var photo = img.bakeOrientation(decoded);
  if (cropRatio != null) {
    final ratio = photo.height > photo.width ? 1 / cropRatio : cropRatio;
    final width = (photo.height * ratio).round().clamp(1, photo.width);
    final height = (photo.width / ratio).round().clamp(1, photo.height);
    photo = img.copyCrop(
      photo,
      x: (photo.width - width) ~/ 2,
      y: (photo.height - height) ~/ 2,
      width: width,
      height: height,
    );
  }
  if (strength > 0 && recipe != null) {
    applyFilterRecipe(photo, recipe, strength);
  } else if (strength > 0 && lutJson != null) {
    _applyLut(photo, lutJson, strength);
  }
  File(outputPath).writeAsBytesSync(
    png ? img.encodePng(photo, level: 1) : img.encodeJpg(photo, quality: 95),
  );
}

void _applyLut(img.Image photo, String lutJson, double strength) {
  final lut = jsonDecode(lutJson) as Map<String, dynamic>;
  final size = lut['size'] as int;
  final values = Float32List.fromList(
    (lut['data'] as List).map((value) => (value as num).toDouble()).toList(),
  );

  final grid = List.generate(256, (channel) {
    final coordinate = channel * (size - 1) / 255;
    final index = coordinate.floor().clamp(0, size - 2);
    return (index: index, fraction: coordinate - index);
  });
  final blueStride = size * size * 4;
  final greenStride = size * 4;

  for (final pixel in photo) {
    final red = grid[pixel.r.toInt()];
    final green = grid[pixel.g.toInt()];
    final blue = grid[pixel.b.toInt()];
    final origin =
        red.index * 4 + green.index * greenStride + blue.index * blueStride;
    final r = red.fraction, g = green.fraction, b = blue.fraction;

    // Walk the three cube axes in descending fractional order, as in Moment.
    final (first, second, high, middle, low) = r >= g
        ? (g >= b
              ? (4, greenStride, r, g, b)
              : (r >= b ? (4, blueStride, r, b, g) : (blueStride, 4, b, r, g)))
        : (b >= g
              ? (blueStride, greenStride, b, g, r)
              : (b >= r
                    ? (greenStride, blueStride, g, b, r)
                    : (greenStride, 4, g, r, b)));
    final end = origin + 4 + greenStride + blueStride;
    final w0 = (1 - high) * strength * 255;
    final w1 = (high - middle) * strength * 255;
    final w2 = (middle - low) * strength * 255;
    final w3 = low * strength * 255;
    int channel(int offset, num original) =>
        (original * (1 - strength) +
                values[origin + offset] * w0 +
                values[origin + first + offset] * w1 +
                values[origin + first + second + offset] * w2 +
                values[end + offset] * w3)
            .round()
            .clamp(0, 255);
    pixel.setRgb(channel(0, pixel.r), channel(1, pixel.g), channel(2, pixel.b));
  }
}
