#include tools.glsl
#include swarm_state.glsl
layout(location = 0) in vec4 at;
out float light;

void main() {
    vec4 u = fate(uint(gl_VertexID) + 90001u);
    vec3 p = at.xyz;
    // Дальние от оси частицы в кувырке чуть отстают: рой закручивается, а не вертится как деревяшка.
    float lag = -w.spin.w * (0.015 + 0.055 * min(length(p), 1.6)) * (0.4 + 0.9 * u.x), c = cos(lag), n = sin(lag);
    vec3 axis = w.spin.xyz;
    p = p * c + cross(axis, p) * n + axis * dot(axis, p) * (1.0 - c);
    p = w.turn[0].xyz * p.x + w.turn[1].xyz * p.y + w.turn[2].xyz * p.z;
    float away = w.distance - p.z;
    const float focal = 3.15;
    gl_Position = vec4(-9, -9, 0, 1);
    gl_PointSize = 1.0;
    light = 0.0;
    if (away < 0.35) { return; }
    gl_Position = vec4(p.x * focal * w.size.y / w.size.x, p.y * focal, 0.5 * away, away);
#ifdef LIGHT
    const float big = 1.95;
#else
    const float big = 1.0;
#endif
    float size = big * w.size.y * 0.0046 * (0.55 + 0.9 * u.y * u.y) * 4.2 / away;
    gl_PointSize = clamp(size, 1.0, w.size.y * 0.028 * big);
    float deep = clamp(0.55 + 0.62 * p.z, 0.07, 1.9), twinkle = 0.8 + 0.2 * sin(w.time * (2.0 + 5.0 * u.z) + u.w * 40.0);
    light = at.w * deep * twinkle * min(size * size, 1.0) * ramp(0.35, 1.2, away) * (0.10 + 0.90 * w.presence)
        // Свет копится за несколько кадров: неподвижная частица не должна разгораться.
        * (0.25 + 1.6 * (1.0 - w.keep));
}
