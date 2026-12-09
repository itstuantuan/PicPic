#include <flutter/runtime_effect.glsl>

uniform vec2 inputSize;
uniform vec3 tint;
uniform float saturation;
uniform float contrast;
uniform float fade;
uniform float night;
uniform float grain;
uniform vec4 phone;
uniform vec3 pocket;
uniform sampler2D cameraImage;
out vec4 fragColor;

float noise(vec2 p) {
  return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Use pixel centers for the linear taps regardless of the input sampler.
vec3 sampleLinear(vec2 uv) {
  vec2 point = clamp(uv * inputSize - 0.5, vec2(0.0), inputSize - 1.0);
  vec2 center = floor(point) + 0.5;
  vec2 fraction = fract(point);
  vec3 left = mix(texture(cameraImage, center / inputSize).rgb,
    texture(cameraImage, (center + vec2(0, 1)) / inputSize).rgb, fraction.y);
  vec3 right = mix(texture(cameraImage, (center + vec2(1, 0)) / inputSize).rgb,
    texture(cameraImage, (center + vec2(1, 1)) / inputSize).rgb, fraction.y);
  return mix(left, right, fraction.x);
}

vec3 neighbors(vec2 uv, float radius) {
  vec2 x = vec2(radius, 0);
  vec2 y = vec2(0, radius);
  return (sampleLinear(uv + x) + sampleLinear(uv - x)
        + sampleLinear(uv + y) + sampleLinear(uv - y)) * 0.25;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / inputSize;
  vec2 sampleUV = uv;
#ifdef IMPELLER_TARGET_OPENGLES
  sampleUV.y = 1.0 - sampleUV.y;
#endif
  vec4 pixel = texture(cameraImage, sampleUV);
  vec3 base = pixel.rgb;
  if (phone.x > 0.0) {
    base = mix(base, neighbors(sampleUV, phone.x / 1000.0), 0.6);
  } else if (pocket.x > 0.0) {
    vec3 low = neighbors(sampleUV, 0.001);
    base = clamp(base + clamp((base - low) * pocket.x, -0.025, 0.025), 0.0, 1.0);
  }

  float lum = dot(base, vec3(.299, .587, .114));
  vec3 color = mix(vec3(lum), base, saturation) * tint;
  color = (color - 0.5) * contrast + 0.5;
  if (pocket.x > 0.0) {
    color -= vec3(pocket.y) * smoothstep(.55, 1.0, lum);
    color += vec3(pocket.z) * pow(1.0 - lum, 3.0);
    color += vec3(-.004, .003, .004) * (1.0 - smoothstep(.1, .5, lum));
  } else {
    color = color * (1.0 - fade * 1.5) + fade;
    if (phone.x > 0.0) {
      color = clamp((color - phone.y * .5) / (1.0 - phone.y * 1.5), 0.0, 1.0);
      vec2 p = floor(uv * vec2(1000.0, 1000.0 * inputSize.y / inputSize.x));
      float shadow = 1.0 - smoothstep(.05, .65, lum);
      float mono = noise(p + 19.0) - .5;
      vec3 chroma = vec3(noise(p + vec2(37, 11)), noise(p + vec2(13, 59)),
        noise(p + vec2(79, 23))) - .5;
      color += mono * phone.z * shadow + chroma * phone.w * shadow;
    } else {
      vec3 shadows = vec3(-.035, .027, .045) * (1.0 - smoothstep(.1, .65, lum));
      vec3 highlights = vec3(.065, .015, -.04) * smoothstep(.45, 1.0, lum);
      color += night * (shadows + highlights);
      color *= 1.0 - .16 * smoothstep(.3, .78, length((uv - .5) * vec2(1.0, .85)));
    }
  }

  color += (noise(floor(uv * inputSize)) - .5) * grain * .12;
  fragColor = vec4(clamp(color, 0.0, 1.0) * pixel.a, pixel.a);
}
