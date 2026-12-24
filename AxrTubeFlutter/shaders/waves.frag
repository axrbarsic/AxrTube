#version 460 core
// «Волны 3D»: полёт по ущелью, склоны которого поднимает звук.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uFlown;    // сколько рядов рельефа пролетели
uniform float uEnergy;   // общая громкость
uniform vec3 uDark;
uniform vec3 uMiddle;
uniform vec3 uBright;
uniform sampler2D uSound; // строка 0 — самое свежее мгновение

out vec4 color;

const float kRows = 96.0;
const float kRow = 0.16;   // длина одного ряда
const float kFar = 14.0;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Русло извивается: камера и склоны следуют одной линии.
float bend(float z) { return sin(z * 0.21) * 0.9 + sin(z * 0.087 + 1.7) * 1.4; }

// Громкость над местом: басы у русла, высокие на гребнях, прошлое вдали.
float loud(float side, float ahead) {
  float band = clamp(abs(side) / 3.4, 0.0, 1.0);
  float row = (ahead / kRow + fract(uFlown) + 0.5) / kRows;
  float inside = step(row, 0.995);
  return texture(uSound, vec2((0.5 + band * 23.0) / 24.0, min(row, 0.995))).r * inside * smoothstep(kFar, kFar * 0.6, ahead);
}

// x — высота, y — громкость.
vec2 land(vec2 p, float way) {
  float z = p.y + way, side = p.x - bend(z);
  float wall = smoothstep(0.35, 3.2, abs(side));
  float rock = noise(vec2(p.x, z) * 0.9) * 0.62 + noise(vec2(p.x, z) * 2.3 + 7.0) * 0.26;
  float sound = loud(side, p.y);
  return vec2(wall * (0.55 + rock * 1.25) + rock * 0.12 + sound * (0.22 + 1.15 * wall), sound);
}

float sparks(vec2 p, float level) {
  // Повёрнутая сетка и большой случайный сдвиг: рядов не видно.
  vec2 place = mat2(0.80, 0.60, -0.60, 0.80) * p * 22.0 * exp2(-level) + level * 37.0;
  vec2 cell = floor(place);
  float luck = hash(cell);
  vec2 to = fract(place) - 0.5 - (vec2(hash(cell + 9.0), hash(cell + 23.0)) - 0.5) * 0.76;
  float size = 0.05 + 0.07 * luck;
  return smoothstep(size, 0.0, length(to)) * step(0.45, luck) * (0.65 + 0.35 * sin(uTime * (1.0 + luck * 4.0) + luck * 40.0));
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  vec2 uv = (at * 2.0 - uSize) / uSize.y * vec2(1.0, -1.0);
  float way = uFlown * kRow;

  float slope = bend(way + 1.2) - bend(way);
  vec3 eye = vec3(bend(way), 1.05 + 0.06 * sin(uTime * 0.7), 0.0);
  float roll = slope * -0.16;
  uv = mat2(cos(roll), -sin(roll), sin(roll), cos(roll)) * uv;
  vec3 ray = normalize(vec3(uv.x + slope * 0.7, uv.y - 0.16, 1.35));

  // Шаг растёт с расстоянием: вблизи точно, вдали дёшево.
  float t = 0.12, before = t;
  vec2 ground = vec2(0.0);
  float hit = 0.0;
  for (int i = 0; i < 44; i++) {
    vec3 p = eye + ray * t;
    ground = land(p.xz, way);
    float gap = p.y - ground.x;
    if (gap < 0.002 * t) { hit = 1.0; break; }
    if (t > kFar || p.y > 3.6) { break; }
    before = t;
    t += max(gap * 0.46, 0.012 * t);
  }

  float sky = exp(-abs(uv.y - 0.12) * 2.4) * (0.05 + 0.26 * uEnergy);
  sky += smoothstep(0.45, 0.95, noise(vec2(uv.x * 1.6 + uTime * 0.03, uv.y * 3.0))) * 0.10;
  float light = sky;

  if (hit > 0.5) {
    // Уточняем место касания, иначе на склонах видны ступени.
    for (int i = 0; i < 4; i++) {
      float middle = (before + t) * 0.5;
      vec3 p = eye + ray * middle;
      if (p.y < land(p.xz, way).x) { t = middle; } else { before = middle; }
    }
    vec3 p = eye + ray * t;
    ground = land(p.xz, way);
    float e = 0.012 + 0.010 * t;
    vec3 normal = normalize(vec3(ground.x - land(p.xz + vec2(e, 0.0), way).x, e, ground.x - land(p.xz + vec2(0.0, e), way).x));
    float sun = max(dot(normal, normalize(vec3(-0.80, 0.42, 0.30))), 0.0);
    float moon = max(dot(normal, normalize(vec3(0.85, 0.40, -0.10))), 0.0);
    float rim = pow(1.0 - clamp(dot(normal, -ray), 0.0, 1.0), 4.0);
    float top = smoothstep(0.3, 2.2, ground.x);
    light = 0.015 + sun * sun * (0.35 + 0.5 * top) + moon * moon * 0.16 + rim * (0.06 + 0.22 * uEnergy);
    light += ground.y * ground.y * (0.25 + 1.3 * top) * (0.35 + sun + 0.5 * moon);

    // Искры привязаны к местности. Чем дальше, тем крупнее клетка, чтобы искра не была мельче точки экрана.
    float level = max(floor(log2(max(t, 0.5))), -1.0);
    light += sparks(p.xz + vec2(0.0, way), level) * (1.0 - fract(log2(max(t, 0.5)))) * (0.10 + 1.9 * ground.y);
    light += sparks(p.xz + vec2(0.0, way), level + 1.0) * fract(log2(max(t, 0.5))) * (0.10 + 1.9 * ground.y);

    // Дымка лежит в ложбинах и съедает даль.
    light += exp(-max(ground.x, 0.0) * 5.0) * smoothstep(0.35, 0.8, noise(vec2(p.x, p.z + way) * 0.8 + uTime * 0.08)) * (0.02 + 0.13 * uEnergy);
    light = light * (0.30 + 0.90 * smoothstep(0.05, 0.7, light));
    light = mix(light, sky + 0.03, 1.0 - exp(-t * t * 0.012));
  }

  light = 1.0 - exp(-light * 1.9);
  // Зерно убирает полосы на плавных переходах.
  light += (hash(at + fract(uTime) * 61.0) - 0.5) * 0.018;
  light = clamp(light, 0.0, 1.0);
  vec3 tone = light < 0.5 ? mix(uDark, uMiddle, light * 2.0) : mix(uMiddle, uBright, light * 2.0 - 1.0);
  color = vec4(tone, 1.0);
}
