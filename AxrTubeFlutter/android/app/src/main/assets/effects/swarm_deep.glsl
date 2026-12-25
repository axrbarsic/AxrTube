// Рёбра четырёхмерного куба, который поворачивается сразу в трёх плоскостях.
vec3 tesseract(Figure f, vec4 u, float time) {
    int pick = int(u.x * 4096.0), axis = pick & 3;
    vec4 v = vec4((pick & 4) != 0 ? 1 : -1, (pick & 8) != 0 ? 1 : -1, (pick & 16) != 0 ? 1 : -1, (pick & 32) != 0 ? 1 : -1);
    v[axis] = u.y * 2.0 - 1.0;
    vec3 t = time * f.pace * (0.5 + f.a.xyz) + f.b.xyz * tau;
    vec3 c = cos(t), s = sin(t);
    v.xw = vec2(v.x * c.x - v.w * s.x, v.x * s.x + v.w * c.x);
    v.yw = vec2(v.y * c.y - v.w * s.y, v.y * s.y + v.w * c.y);
    v.yz = vec2(v.y * c.z - v.z * s.z, v.y * s.z + v.z * c.z);
    return v.xyz * 1.45 / (2.9 - v.w) + fuzz(u.zw, u.w, 0.018);
}
// Кристаллическая решётка: то куб, то шар, и по ней ходят волны.
vec3 lattice(Figure f, vec4 u, float time) {
    float n = float(3 + f.folds % 4);
    int axis = int(fract(u.w * 37.0) * 3.0);
    vec3 p = floor(vec3(u.xyz) * n) / (n - 1.0);
    if (u.w > 0.25) { p[axis] = fract(u[axis] * 91.7 + u.w * 13.0); }
    p = p * 2.0 - 1.0;
    vec3 ball_ = normalize(p + 1e-4) * max(abs(p.x), max(abs(p.y), abs(p.z)));
    p = mix(p * 0.74, ball_, ramp(0.25, 0.75, f.a.x));
    return p + (0.05 + 0.12 * f.a.y) * sin(p.yzx * (2.0 + 3.0 * f.a.z) + time * f.pace * 2.0 + f.b.x * tau) + fuzz(u.yz, u.w, 0.014);
}
// Гироид: поверхность, которая ходами пронизывает шар насквозь.
vec3 gyroid(Figure f, vec4 u, float time) {
    vec3 p = ball(u.xy) * pow(u.z, 0.34), shift = f.b.xyz * tau + time * f.pace * vec3(0.5, 0.3, 0.4);
    float often = 3.2 + 3.0 * f.a.x;
    for (int i = 0; i < 4; i++) {
        vec3 q = p * often + shift, s = sin(q), c = cos(q);
        float g = dot(s, c.yzx) - (f.a.y - 0.5) * 0.9;
        vec3 slope = c * c.yzx - s * s.zxy;
        p -= slope * g / max(dot(slope, slope), 0.25) / often;
    }
    return p * 1.02;
}
// Бублик, сплетённый из нитей, которые навиты навстречу друг другу.
vec3 braid(Figure f, vec4 u, float time) {
    float strands = float(3 + f.folds), id = floor(u.y * strands), way = u.z < 0.5 ? 1.0 : -1.0, t = u.x * tau;
    float around = (id / strands) * tau + way * float(f.turns) * t + time * f.pace * 1.2 * way;
    float r = (0.24 + 0.16 * f.a.x) * (1.0 + 0.22 * f.a.y * sin(float(f.turns) * t + time * 1.5));
    float wide = 0.72 + r * cos(around);
    return vec3(wide * cos(t), wide * sin(t), r * sin(around)) + fuzz(u.xw, u.w, 0.02);
}
// Спирали от полюса к полюсу, две оболочки крутятся навстречу.
vec3 globe(Figure f, vec4 u, float time) {
    int nest = u.z < 0.68 ? 0 : 1;
    float way = nest == 0 ? 1.0 : -1.0, y = sin((u.x - 0.5) * 3.14159), strands = float(4 + f.folds);
    float t = floor(u.y * strands) / strands * tau + way * (y * (1.0 + 4.0 * f.a.x) + time * f.pace * 1.1);
    float r = (nest == 0 ? 0.98 : 0.5) * (1.0 + (0.08 + 0.16 * f.a.y) * sin(float(f.turns) * 1.5 * y * 3.14159 + f.b.x * tau + time * 2.0));
    float belt = sqrt(max(1.0 - y * y, 0.0));
    return vec3(belt * cos(t), y, belt * sin(t)) * r + fuzz(u.xw, u.w, 0.018);
}
