#include tools.glsl
#include swarm_state.glsl
#include swarm_solids.glsl
#include swarm_living.glsl
#include swarm_deep.glsl
#include swarm_space.glsl
#include swarm_choice.glsl
#include swarm_fly.glsl
// «Импульс»: частицы долетают до места за доли секунды и никогда не проскакивают мимо.
void main() {
    uint id = uint(gl_VertexID);
    vec4 u = fate(id), v = fate(id + 7000003u);
    vec4 place = at, rush = speed;
    if (w.isNew != 0) { place = vec4(ball(v.xy) * (0.3 + 1.6 * v.z), 0); rush = vec4(0); }
    float dt = w.dt;
    vec3 p = place.xyz, s = rush.xyz, blow = wind(p, w.time);

    float since = w.age - mix(v.x, u.x, w.order) * w.spread;
    bool moved = since >= 0.0, side = v.y < (moved ? w.share : w.shareBefore);
    Figure f = figures[(moved ? 0 : 2) + (side ? 1 : 0)];
    float beat = w.shock * exp(-w.sinceShock * 7.0);
    vec3 goal = shape(f, u, w.time, w.voice, beat);
    float loud = value(history, 0, 24, abs(fract(u.x * float(f.folds) + 0.25) * 2.0 - 1.0));
    float far = length(goal);
    vec3 outward = goal / max(far, 0.12);
    goal *= 1.0 + w.swell * (loud * (0.25 + 0.75 * v.z) + 0.3 * w.voice) * (side ? 0.6 : 1.0) - 0.08 * w.swell;
    // Удар проходит по фигуре изнутри наружу гребнем.
    float front = (far - w.sinceShock * 5.0) / 0.20, crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 2.2);
    goal += outward * crest * (0.16 + 0.30 * v.w * v.w);
    // Редкие искры вылетают на громких полосах звука.
    goal += outward * loud * ramp(0.90, 1.0, v.w) * 0.55 + blow * (0.004 + 0.022 * w.energy * v.w * v.w);

    // Летит по дуге: вокруг чего, решает выступление, у каждой частицы изгиб чуть свой.
    vec3 axis = normalize(vec3(sin(float(w.style) * 2.4), cos(float(w.style) * 1.7), 0.6) + 0.35 * (v.xyz - 0.5));
    goal += cross(axis, goal - p) * w.damping * (0.6 + 0.8 * v.z) * ((w.style & 1) != 0 ? 1.0 : -1.0);
    // Разгон тоже плавный: быстрота нарастает за первые сотые секунды.
    float haste = w.stiffness * (0.75 + 0.5 * v.z) * (moved ? 0.35 + 0.65 * ramp(0.0, 0.03, since) : 1.0) * (0.12 + 0.88 * w.presence);
    // Точное решение для пружины без отскока: одинаково плавно при любой частоте кадров.
    vec3 gap = p - goal, n = s + haste * gap;
    float fade = exp(-haste * dt);
    p = goal + (gap + n * dt) * fade;
    s = (s - haste * n * dt) * fade;

    float fast = length(s);
    float heat = 0.34 + 1.35 * loud + min(fast * 0.012, 0.35) + 1.6 * crest + 0.2 * w.flash;
    place = vec4(p, place.w + (heat - place.w) * min(dt * 24.0, 1.0));
    rush = vec4(s, 0);
    at_now = place;
    speed_now = rush;
}
