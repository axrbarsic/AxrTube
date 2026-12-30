#include tools.glsl
#include swarm_state.glsl
// Быстрая частица тянется чертой вдоль своего пути: так глаз видит движение, а не прыжки точек.
layout(location = 0) in vec4 now_at;
layout(location = 1) in vec4 was_at;
out vec2 dash_at;
out float along, wide, light;

vec4 pulseCast(vec3 p, vec4 turn[3]) {
    p = turn[0].xyz * p.x + turn[1].xyz * p.y + turn[2].xyz * p.z;
    float away = w.distance - p.z;
    return vec4(p.x * 3.15 * w.size.y / w.size.x, p.y * 3.15, p.z, away);
}

void main() {
    vec4 u = fate(uint(gl_InstanceID) + 90001u);
    // Черта идёт ровно от места в прошлом кадре: соседние кадры смыкаются в непрерывный путь.
    vec4 now = pulseCast(now_at.xyz, w.turn), was = w.isNew != 0 ? now : pulseCast(was_at.xyz, w.turnWas);
    gl_Position = vec4(-9, -9, 0, 1);
    dash_at = vec2(0);
    along = 0.0;
    wide = 1.0;
    light = 0.0;
    if (min(now.w, was.w) < 0.35) { return; }
    vec2 a = now.xy / now.w * w.size * 0.5, b = was.xy / was.w * w.size * 0.5, way = a - b;
#ifdef LIGHT
    const float big = 1.7;
#else
    const float big = 1.0;
#endif
    float run = length(way), size = big * w.size.y * 0.0040 * (0.5 + 0.9 * u.y * u.y) * 4.2 / now.w;
    float r = clamp(size * 0.5, 0.8, w.size.y * 0.014), half_ = min(run * 0.5, w.size.y * 0.5);
    way = run > 0.01 ? way / run : vec2(1, 0);
    vec2 at = vec2((gl_VertexID & 1) != 0 ? half_ + r : -half_ - r, (gl_VertexID & 2) != 0 ? r : -r);
    vec2 place = (a + b) * 0.5 + way * at.x + vec2(-way.y, way.x) * at.y;
    gl_Position = vec4(place / (w.size * 0.5), 0.5, 1);
    dash_at = at;
    along = half_;
    wide = r;
    float deep = clamp(0.55 + 0.72 * now.z, 0.05, 2.0);
    // Черта несёт почти тот же свет, что и точка: он размазан вдоль пути, как на снимке с выдержкой.
    light = now_at.w * deep * min(size * size, 1.0) * ramp(0.35, 1.2, now.w) * (0.10 + 0.90 * w.presence)
        * pow(r / (r + half_), 0.98) * (0.75 + 0.9 * step(0.86, u.x)) * (0.25 + 1.6 * (1.0 - w.keep));
}
