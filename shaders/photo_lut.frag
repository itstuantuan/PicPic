#include <flutter/runtime_effect.glsl>

uniform vec2 inputSize;
uniform float lutSize;
uniform sampler2D cameraImage;
uniform sampler2D lutImage;

out vec4 fragColor;

vec3 lookup(vec3 p) {
  p = clamp(p, 0.0, lutSize - 1.0);
  vec2 uv = vec2(
    (p.x + p.y * lutSize + 0.5) / (lutSize * lutSize),
    (p.z + 0.5) / lutSize
  );
  return texture(lutImage, uv).rgb;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / inputSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec4 pixel = texture(cameraImage, uv);
  vec3 coord = clamp(pixel.rgb, 0.0, 1.0) * (lutSize - 1.0);
  vec3 i = floor(coord);
  vec3 f = fract(coord);
  vec3 d1;
  vec3 d2;
  if (f.x >= f.y) {
    if (f.y >= f.z) {
      d1 = vec3(1, 0, 0);
      d2 = vec3(1, 1, 0);
    } else if (f.x >= f.z) {
      d1 = vec3(1, 0, 0);
      d2 = vec3(1, 0, 1);
    } else {
      d1 = vec3(0, 0, 1);
      d2 = vec3(1, 0, 1);
    }
  } else if (f.z >= f.y) {
    d1 = vec3(0, 0, 1);
    d2 = vec3(0, 1, 1);
  } else if (f.z >= f.x) {
    d1 = vec3(0, 1, 0);
    d2 = vec3(0, 1, 1);
  } else {
    d1 = vec3(0, 1, 0);
    d2 = vec3(1, 1, 0);
  }
  float hi = max(max(f.x, f.y), f.z);
  float lo = min(min(f.x, f.y), f.z);
  float mid = f.x + f.y + f.z - hi - lo;
  vec3 rgb = (1.0 - hi) * lookup(i) + (hi - mid) * lookup(i + d1)
    + (mid - lo) * lookup(i + d2) + lo * lookup(i + vec3(1.0));
  fragColor = vec4(rgb * pixel.a, pixel.a);
}
