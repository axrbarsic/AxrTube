struct Figure {
    int kind, folds, copies, turns;
    vec4 a, b, c;
    float gap, size, seed, pace;
};
const float tau = 6.2831853;

vec3 spinY(vec3 p, float t) { float c = cos(t), s = sin(t); return vec3(p.x * c + p.z * s, p.y, p.z * c - p.x * s); }
vec3 spinX(vec3 p, float t) { float c = cos(t), s = sin(t); return vec3(p.x, p.y * c - p.z * s, p.y * s + p.z * c); }
vec3 spinZ(vec3 p, float t) { float c = cos(t), s = sin(t); return vec3(p.x * c - p.y * s, p.x * s + p.y * c, p.z); }
// Точка на шаре, без сгущения у полюсов.
vec3 ball(vec2 u) {
    float z = u.y * 2.0 - 1.0, r = sqrt(max(1.0 - z * z, 0.0)), t = u.x * tau;
    return vec3(r * cos(t), z, r * sin(t));
}
// Нитка вокруг линии: густая в середине.
vec3 fuzz(vec2 u, float w, float wide) { return ball(u) * wide * w * w; }

float superform(float t, float m, vec3 n) {
    float x = pow(abs(cos(m * t / 4.0)), n.y) + pow(abs(sin(m * t / 4.0)), n.z);
    return clamp(pow(max(x, 1e-4), -1.0 / n.x), 0.15, 1.7);
}
vec3 bloom(Figure f, vec4 u) {
    float t = (u.x - 0.5) * tau, p = asin(clamp(u.y * 2.0 - 1.0, -1.0, 1.0));
    float r = superform(t, float(f.folds), 0.35 + f.a.xyz * vec3(2.2, 2.4, 2.4));
    float q = superform(p, float(f.turns), 0.6 + f.b.xyz * vec3(3.0, 2.0, 2.0));
    float shell = u.z < 0.75 ? 1.0 : 0.35 + 0.4 * f.c.x;
    return vec3(r * cos(t) * q * cos(p), r * sin(t) * q * cos(p), q * sin(p)) * 0.72 * shell;
}
vec3 urchin(Figure f, vec4 u) {
    vec3 d = ball(u.xy);
    float t = atan(d.z, d.x), p = acos(clamp(d.y, -1.0, 1.0));
    float r = 0.62 + (0.12 + 0.26 * f.a.x) * sin(float(f.folds) * t + f.a.y * tau) * sin(float(f.turns) * p)
        + 0.18 * f.a.z * cos(float(f.turns) * t - float(f.folds) * p + f.a.w * tau);
    return d * r * (u.z < 0.8 ? 1.0 : 0.5);
}
// Рёбра куба, октаэдра или икосаэдра, вложенных друг в друга и вращающихся навстречу.
vec3 crystal(Figure f, vec4 u, float time) {
    int pick = int(u.x * 997.0), nest = int(u.z * 3.0), kind = (int(f.a.x * 3.0) + nest * (f.a.y > 0.5 ? 1 : 0)) % 3;
    float along = u.y, x = (pick & 1) != 0 ? 1.0 : -1.0, y = (pick & 2) != 0 ? 1.0 : -1.0, z = (pick & 4) != 0 ? 1.0 : -1.0;
    const float gold = 1.618034;
    vec3 p;
    if (kind == 0) { p = vec3(along * 2.0 - 1.0, x, y) * 0.60; }
    else if (kind == 1) { p = vec3(x * along, y * (1.0 - along), 0.0) * 1.05; }
    else if ((pick >> 3) % 5 == 0) { p = vec3(0.0, along * 2.0 - 1.0, x * gold) * 0.52; }
    else { p = mix(vec3(0.0, x, y * gold), vec3(z * gold, 0.0, y), along) * 0.52; }
    int axis = (pick / 40) % 3;
    p = axis == 0 ? p : axis == 1 ? p.yzx : p.zxy;
    float turn = time * f.pace * ((nest & 1) != 0 ? -0.8 : 0.5) + f.b.x * tau;
    p = spinX(spinY(p, turn), turn * f.b.y);
    return p * (1.0 - 0.30 * float(nest)) + fuzz(u.zw, u.w, 0.022);
}
vec3 starry(Figure f, vec4 u) {
    vec3 d = ball(u.xy), n = normalize(vec3(0.0, 1.0, 1.618034));
    vec3 s = abs(d);
    float near = max(dot(s, n), max(dot(s, n.yzx), dot(s, n.zxy)));
    float peak = pow(ramp(0.80 + 0.08 * f.a.y, 1.0, near), 1.0 + 2.5 * f.a.x);
    return d * (0.34 + 0.12 * f.a.z + 0.72 * peak);
}

vec3 knot(Figure f, vec4 u) {
    float p = float(2 + f.folds % 4), q = float(f.turns % 5 + (f.turns % 5 == int(p) ? 3 : 1)), t = u.x * tau;
    float r = 0.70 + (0.16 + 0.14 * f.a.x) * cos(q * t);
    vec3 middle = vec3(r * cos(p * t), r * sin(p * t), (0.18 + 0.24 * f.a.y) * sin(q * t));
    float around = u.y * tau, wide = 0.035 + 0.09 * f.a.z;
    return middle + (vec3(cos(p * t), sin(p * t), 0.0) * cos(around) + vec3(0, 0, 1) * sin(around)) * wide * (u.z < 0.6 ? 1.0 : u.w);
}
vec3 loops(Figure f, vec4 u, float time) {
    float t = u.x * tau, slow = time * 0.12 * f.pace;
    vec3 often = vec3(1 + f.folds % 5, 2 + f.turns % 4, 1 + (f.folds + f.turns) % 5);
    vec3 p = sin(often * t + f.a.xyz * tau + slow * vec3(1.0, 1.3, 0.7));
    p += 0.35 * f.b.x * sin(often.zxy * 2.0 * t + f.b.yzw * tau);
    return p * vec3(0.80, 0.68, 0.62) + fuzz(u.zw, u.y, 0.05 + 0.05 * f.c.x);
}
// Узор калейдоскопа: в каждом секторе одни и те же линии, соседний сектор отражён, а узор ещё и выгнут в глубину.
vec3 mandala(Figure f, vec4 u, float time) {
    int sectors = f.folds * 2, sector = int(u.x * float(sectors)), line = int(u.z * 5.0);
    float wide = tau / float(sectors), s = u.y, id = float(line);
    vec4 k = fract(f.a * (id + 1.7) * 3.1 + f.b);
    float bend = 0.5 + 0.5 * sin((1.0 + floor(k.x * 4.0)) * s * 3.14159 + k.y * tau + time * 0.35 * f.pace);
    float angle = wide * (line == 0 ? 0.0 : bend);
    float r = line == 4 ? 0.35 + 0.6 * k.w + 0.12 * sin(s * 3.14159 * 2.0) : 0.10 + 0.92 * s;
    if (line == 4) { angle = wide * s; }
    if ((sector & 1) != 0) { angle = -angle; }
    angle += float((sector + 1) / 2) * 2.0 * wide;
    float deep = (f.c.x - 0.5) * 0.9 * (r * r) + 0.22 * f.c.y * sin(s * 3.14159 * (1.0 + floor(k.z * 3.0)) + time * 0.5);
    return vec3(r * cos(angle), r * sin(angle), deep) + fuzz(u.wx, u.w, 0.03);
}
vec3 flower(Figure f, vec4 u, float time) {
    int layer = int(u.z * 3.0);
    float n = float(f.folds), t = u.x * tau, open = 0.55 + 0.35 * f.a.x + 0.12 * sin(time * 0.8);
    float petal = pow(abs(cos(n * t * 0.5)), 0.35 + 0.9 * f.a.y), edge = u.w < 0.45 ? 1.0 : sqrt(u.y);
    float r = petal * edge * (1.0 - 0.24 * float(layer));
    float up = r * r * open * (0.6 + 0.55 * float(layer)) - 0.32 + 0.10 * sin(n * t + f.a.z * tau) * r;
    return spinZ(vec3(r * cos(t), r * sin(t), up), float(layer) * 3.14159 / n);
}
