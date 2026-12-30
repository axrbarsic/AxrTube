#include tools.glsl
#include sea_state.glsl
// Быстрая искра смазывается в чёрточку, как на снимке с выдержкой.
// Первый проход рисует сами искры, второй — их отражение в воде.
layout(location = 0) in vec4 at;
layout(location = 1) in vec4 speed;
uniform float scale;
flat out float light;
flat out vec3 trail_;

void main() {
    vec3 p = at.xyz;
    float glow = at.w, big = 1.0;
#ifdef LIGHT
    // Искр меньше, поэтому каждая крупнее; отражается только половина.
    big = 2.1;
    if (glow < 0.01 || gl_InstanceID == 1 && (gl_VertexID & 1) == 1) { light = 0.0; trail_ = vec3(1, 0, 1); gl_PointSize = 1.0; gl_Position = vec4(-9, -9, 0, 1); return; }
#endif
    // Дальняя сторона буквы темнее ближней: так виден объём.
    glow *= 0.55 + 0.45 * ramp(s.thick * 0.6, -s.thick * 0.6, p.z + s.deck * 0.2);
    if (gl_InstanceID == 1) {
        float level = tide(p.x, p.z), up = p.y - level;
        if (up < 1.5) { glow = 0.0; }
        float ripple = noise(vec2(p.x / (s.deck * 0.5), up / (s.deck * 0.10) + s.time * 2.6)) - 0.5;
        p.x += ripple * (2.0 + up * 0.16);
        p.y = level - up * 0.92;
        glow *= 0.40 * exp(-up / (s.deck * 2.6));
    }
    vec3 spot = seen(p), v = speed.xyz;
    if (gl_InstanceID == 1) { v.y = -v.y; }
    vec2 trail = (spot.xy - seen(p - v * 0.011).xy) * scale;
    float grit = chance(uint(gl_VertexID), 3.0).z, size = big * s.spark * (0.78 + 0.62 * grit * grit) * clamp(spot.z, 0.2, 7.0) * scale;
    float run = min(length(trail), 13.0 * scale), body = max(size, 1.0);
    run = run > body * 0.5 ? run : 0.0;
    gl_Position = onScreen(spot.xy - (run > 0.0 ? normalize(trail) * run * 0.5 / scale : vec2(0)));
    gl_PointSize = body + run;
    trail_ = vec3(run > 0.0 ? normalize(trail) : vec2(1, 0), body / gl_PointSize);
    // Тот же свет ложится на большую длину, поэтому след бледнее.
    light = glow * min(size, 1.0) * ramp(9.0, 4.0, spot.z) * mix(1.0, body / gl_PointSize, 0.75);
    if (light < 0.004) { gl_Position = vec4(-9, -9, 0, 1); }
}
