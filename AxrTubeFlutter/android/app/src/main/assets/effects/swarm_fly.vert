#include tools.glsl
#include swarm_state.glsl
#include swarm_solids.glsl
#include swarm_living.glsl
#include swarm_deep.glsl
#include swarm_space.glsl
#include swarm_choice.glsl
#include swarm_fly.glsl
// Толчок, с которым частица срывается с прежнего места.
vec3 leap(int style, vec3 p, vec4 u) {
    vec3 outward = p / max(length(p), 0.15), any = ball(u.zw);
    switch (style) {
    case 0: return outward * (2.2 + 2.5 * u.x) + any * 0.5;
    case 1: return cross(vec3(0.2, 1.0, 0.1), p) * 4.2 + outward * 0.8;
    case 2: return vec3(any.x * 1.3, 3.4 + 1.6 * u.y, any.z * 1.3);
    case 3: return -p * 5.0 + any * 0.4;
    case 4: return vec3(sign(p.y + 0.001) * (2.6 + 1.5 * u.x), any.y * 0.6, any.z);
    default: return any * (1.6 + 2.6 * u.y);
    }
}
const uint dusty = 14u;

void main() {
    uint id = uint(gl_VertexID);
    vec4 u = fate(id), v = fate(id + 7000003u);
    vec4 place = at, rush = speed;
    if (w.isNew != 0) { place = vec4(ball(v.xy) * (0.4 + 2.2 * v.z), 0); rush = vec4(0); }
    float dt = w.dt;
    vec3 p = place.xyz, s = rush.xyz, blow = wind(p, w.time);

    if (id % dusty == 0u) {
        // Редкая пыль вокруг: по ней видно глубину и кувырки.
        s += (blow * (0.05 + 0.22 * w.energy) - s) * min(dt * 1.5, 1.0);
        p += s * dt;
        if (length(p) > 3.4) { p *= -0.97; }
        at_now = vec4(p, 0.10 + 0.25 * w.energy);
        speed_now = vec4(s, 0);
        return;
    }

    float line = u.x, late = mix(v.x, line, w.order) * w.spread, since = w.age - late;
    bool moved = since >= 0.0;
    bool side = v.y < (moved ? w.share : w.shareBefore);
    Figure f = figures[(moved ? 0 : 2) + (side ? 1 : 0)];
    float beat = w.shock * exp(-w.sinceShock * 7.0);
    vec3 goal = shape(f, u, w.time, w.voice, beat);
    // Полосы звука раскладываются по фигуре симметрично, как в калейдоскопе.
    float loud = value(history, 0, 24, abs(fract(line * float(f.folds) + 0.25) * 2.0 - 1.0));
    goal *= 1.0 + w.swell * (loud * (0.35 + 0.65 * v.z) + 0.25 * w.voice) * (side ? 0.6 : 1.0);

    if (moved && since < dt) { s += leap(w.style, p, v) * (0.55 + 0.6 * w.energy + 0.4 * v.w); }
    // Сначала вольный полёт, потом пружина крепнет и ставит частицу на место.
    float hold = moved ? ramp(0.0, 0.8, since) : 1.0, free = 1.0 - hold;
    float k = w.stiffness * (0.55 + 0.9 * v.z) * (0.04 + 0.96 * hold) * (0.10 + 0.90 * w.presence);
    float rub = 2.0 * sqrt(k) * w.damping + 0.5;
    s += (goal - p) * k * dt;
    s += blow * (0.10 + 0.55 * w.energy + 2.2 * free + 1.6 * loud * v.w * v.w + 0.8 * (1.0 - w.presence)) * dt * 2.0;
    // От удара по рою изнутри наружу бежит волна.
    float far = length(p), front = (far - w.sinceShock * 3.6) / 0.22;
    float kick = exp(-front * front) * w.shock * exp(-w.sinceShock * 1.8);
    s += p / max(far, 0.1) * kick * (9.0 + 14.0 * v.w * v.w) * dt * 4.0;
    s *= exp(-rub * dt);
    float fast = length(s);
    if (fast > 9.0) { s *= 9.0 / fast; }
    p += s * dt;
    float heat = 0.42 + 1.25 * loud + 0.35 * min(fast * 0.35, 1.0) + 1.5 * kick + 0.35 * w.flash;
    place = vec4(p, place.w + (heat - place.w) * min(dt * 14.0, 1.0));
    rush = vec4(s, 0);
    at_now = place;
    speed_now = rush;
}
