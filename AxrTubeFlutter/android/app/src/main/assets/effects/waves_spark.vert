#include tools.glsl
#include waves_ground.glsl
// Искры лежат на склонах и привязаны к местности. Четыре слоя: чем ближе, тем гуще.
out float light;

// Три независимых случайных числа на искру: с простым узором они ложились бы пятнами.
vec3 scatter(uint id) {
    uvec3 v = uvec3(id, id * 7u + 13u, id * 31u + 101u) * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return vec3(v >> 8u) / 16777215.0;
}

void main() {
    int layer = gl_VertexID & 3;
    float tile = float(4 << layer);
    vec3 luck = scatter(uint(gl_VertexID));
    vec2 to = vec2((fract((luck.x * tile * 4.0 - w.eye.x) / (tile * 4.0) + 0.5) - 0.5) * tile * 4.0,
                       (fract((luck.y * tile - w.eye.z) / tile + 0.1) - 0.1) * tile);
    float c = cos(w.yaw), n = sin(w.yaw), side = to.x * c - to.y * n, ahead = to.y * c + to.x * n;
    gl_Position = vec4(-9, -9, 0, 1);
    gl_PointSize = 1.0;
    light = 0.0;
    if (ahead < 0.1 || abs(side) > ahead * w.size.x / w.size.y / focal * 1.4 + 0.6) { return; }

    float away = length(to);
    Land at = land(w.eye.x + to.x, to.y, away);
    // Каждая шестая отрывается от склона и плывёт в воздухе, громкий звук бросает её выше.
    bool flies = luck.z < 0.17;
    float age = fract(luck.z * 41.0 + w.time * (0.10 + luck.x * 0.12)), lift = 0.012;
    if (flies) { lift += age * (0.5 + 0.9 * luck.y + 2.2 * at.loud); }
    vec4 place = seen(side, at.height + lift - w.eye.y, ahead);
    if (place.w < 0.12) { return; }
    // На высоком экране меряем по ширине: иначе искры стали бы крупными хлопьями.
    float side_ = min(w.size.x, w.size.y);
#ifdef LIGHT
    side_ *= 1.9;
#endif
    float size = side_ * (flies ? 0.0068 : 0.0058) * (0.6 + 0.8 * luck.x) * focal / place.w;
    gl_Position = place;
    gl_Position.z -= 0.024 * place.w;
    gl_PointSize = clamp(size, 1.0, side_ * 0.030);
    float top = ramp(0.2, 2.2, at.tall), twinkle = 0.75 + 0.25 * sin(w.time * (1.0 + luck.x * 3.0) + luck.y * 40.0);
    float glow = (0.42 + 0.75 * top + at.loud * (0.8 + 1.6 * top)) * twinkle;
    if (flies) { glow = (0.16 + 0.5 * w.energy + at.loud) * ramp(0.0, 0.12, age) * ramp(1.0, 0.45, age); }
    // Слой проступает и гаснет плавно, а у самого глаза искра не слепит.
    light = glow * min(size, 1.0) * ramp(tile * 0.9, tile * 0.6, away) * ramp(0.12, 0.5, place.w) * w.sparks;
}
