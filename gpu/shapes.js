// Из чего рой складывает фигуры. Перевод SwarmShapes.swift и SwarmSolids.swift: имена, номера и числа те же.
export const shapes = /* wgsl */`
struct Figure { kind: i32, folds: i32, copies: i32, turns: i32, a: vec4f, b: vec4f, c: vec4f, gap: f32, size: f32, seed: f32, pace: f32 };
const tau = 6.2831853;
const pi = 3.14159265;

fn spinY(p: vec3f, t: f32) -> vec3f { let c = cos(t); let s = sin(t); return vec3f(p.x * c + p.z * s, p.y, p.z * c - p.x * s); }
fn spinX(p: vec3f, t: f32) -> vec3f { let c = cos(t); let s = sin(t); return vec3f(p.x, p.y * c - p.z * s, p.y * s + p.z * c); }
fn spinZ(p: vec3f, t: f32) -> vec3f { let c = cos(t); let s = sin(t); return vec3f(p.x * c - p.y * s, p.x * s + p.y * c, p.z); }
fn ball(u: vec2f) -> vec3f {
    let z = u.y * 2.0 - 1.0; let r = sqrt(max(1.0 - z * z, 0.0)); let t = u.x * tau;
    return vec3f(r * cos(t), z, r * sin(t));
}
fn fuzz(u: vec2f, w: f32, wide: f32) -> vec3f { return ball(u) * wide * w * w; }

fn superform(t: f32, m: f32, n: vec3f) -> f32 {
    let x = pow(abs(cos(m * t / 4.0)), n.y) + pow(abs(sin(m * t / 4.0)), n.z);
    return clamp(pow(max(x, 1e-4), -1.0 / n.x), 0.15, 1.7);
}
fn bloom(f: Figure, u: vec4f) -> vec3f {
    let t = (u.x - 0.5) * tau; let p = asin(clamp(u.y * 2.0 - 1.0, -1.0, 1.0));
    let r = superform(t, f32(f.folds), 0.35 + f.a.xyz * vec3f(2.2, 2.4, 2.4));
    let q = superform(p, f32(f.turns), 0.6 + f.b.xyz * vec3f(3.0, 2.0, 2.0));
    let shell = select(0.35 + 0.4 * f.c.x, 1.0, u.z < 0.75);
    return vec3f(r * cos(t) * q * cos(p), r * sin(t) * q * cos(p), q * sin(p)) * 0.72 * shell;
}
fn urchin(f: Figure, u: vec4f) -> vec3f {
    let d = ball(u.xy); let t = atan2(d.z, d.x); let p = acos(clamp(d.y, -1.0, 1.0));
    let r = 0.62 + (0.12 + 0.26 * f.a.x) * sin(f32(f.folds) * t + f.a.y * tau) * sin(f32(f.turns) * p)
        + 0.18 * f.a.z * cos(f32(f.turns) * t - f32(f.folds) * p + f.a.w * tau);
    return d * r * select(0.5, 1.0, u.z < 0.8);
}
// Рёбра куба, октаэдра или икосаэдра, вложенных друг в друга и вращающихся навстречу.
fn crystal(f: Figure, u: vec4f, time: f32) -> vec3f {
    let pick = i32(u.x * 997.0); let nest = i32(u.z * 3.0);
    let kind = (i32(f.a.x * 3.0) + nest * select(0, 1, f.a.y > 0.5)) % 3;
    let along = u.y; let gold = 1.618034;
    let x = select(-1.0, 1.0, (pick & 1) != 0); let y = select(-1.0, 1.0, (pick & 2) != 0); let z = select(-1.0, 1.0, (pick & 4) != 0);
    var p: vec3f;
    if (kind == 0) { p = vec3f(along * 2.0 - 1.0, x, y) * 0.60; }
    else if (kind == 1) { p = vec3f(x * along, y * (1.0 - along), 0.0) * 1.05; }
    else if ((pick >> 3u) % 5 == 0) { p = vec3f(0.0, along * 2.0 - 1.0, x * gold) * 0.52; }
    else { p = mix(vec3f(0.0, x, y * gold), vec3f(z * gold, 0.0, y), along) * 0.52; }
    let axis = (pick / 40) % 3;
    if (axis == 1) { p = p.yzx; } else if (axis == 2) { p = p.zxy; }
    let turn = time * f.pace * select(0.5, -0.8, (nest & 1) != 0) + f.b.x * tau;
    p = spinX(spinY(p, turn), turn * f.b.y);
    return p * (1.0 - 0.30 * f32(nest)) + fuzz(u.zw, u.w, 0.022);
}
fn starry(f: Figure, u: vec4f) -> vec3f {
    let d = ball(u.xy); let n = normalize(vec3f(0.0, 1.0, 1.618034)); let s = abs(d);
    let near = max(dot(s, n), max(dot(s, n.yzx), dot(s, n.zxy)));
    let peak = pow(smoothstep(0.80 + 0.08 * f.a.y, 1.0, near), 1.0 + 2.5 * f.a.x);
    return d * (0.34 + 0.12 * f.a.z + 0.72 * peak);
}
fn knot(f: Figure, u: vec4f) -> vec3f {
    let whole = 2 + f.folds % 4; let p = f32(whole); let q = f32(f.turns % 5 + select(1, 3, f.turns % 5 == whole)); let t = u.x * tau;
    let r = 0.70 + (0.16 + 0.14 * f.a.x) * cos(q * t);
    let middle = vec3f(r * cos(p * t), r * sin(p * t), (0.18 + 0.24 * f.a.y) * sin(q * t));
    let around = u.y * tau; let wide = 0.035 + 0.09 * f.a.z;
    return middle + (vec3f(cos(p * t), sin(p * t), 0.0) * cos(around) + vec3f(0.0, 0.0, 1.0) * sin(around)) * wide * select(u.w, 1.0, u.z < 0.6);
}
fn loops(f: Figure, u: vec4f, time: f32) -> vec3f {
    let t = u.x * tau; let slow = time * 0.12 * f.pace;
    let often = vec3f(f32(1 + f.folds % 5), f32(2 + f.turns % 4), f32(1 + (f.folds + f.turns) % 5));
    var p = sin(often * t + f.a.xyz * tau + slow * vec3f(1.0, 1.3, 0.7));
    p += 0.35 * f.b.x * sin(often.zxy * 2.0 * t + f.b.yzw * tau);
    return p * vec3f(0.80, 0.68, 0.62) + fuzz(u.zw, u.y, 0.05 + 0.05 * f.c.x);
}
// Узор калейдоскопа: соседний сектор отражён, а узор ещё и выгнут в глубину.
fn mandala(f: Figure, u: vec4f, time: f32) -> vec3f {
    let sectors = f.folds * 2; let sector = i32(u.x * f32(sectors)); let line = i32(u.z * 5.0);
    let wide = tau / f32(sectors); let s = u.y;
    let k = fract(f.a * (f32(line) + 1.7) * 3.1 + f.b);
    let bend = 0.5 + 0.5 * sin((1.0 + floor(k.x * 4.0)) * s * pi + k.y * tau + time * 0.35 * f.pace);
    var angle = wide * select(bend, 0.0, line == 0);
    var r = 0.10 + 0.92 * s;
    if (line == 4) { r = 0.35 + 0.6 * k.w + 0.12 * sin(s * pi * 2.0); angle = wide * s; }
    if ((sector & 1) != 0) { angle = -angle; }
    angle += f32((sector + 1) / 2) * 2.0 * wide;
    let deep = (f.c.x - 0.5) * 0.9 * (r * r) + 0.22 * f.c.y * sin(s * pi * (1.0 + floor(k.z * 3.0)) + time * 0.5);
    return vec3f(r * cos(angle), r * sin(angle), deep) + fuzz(u.wx, u.w, 0.03);
}
fn flower(f: Figure, u: vec4f, time: f32) -> vec3f {
    let layer = floor(u.z * 3.0); let n = f32(f.folds); let t = u.x * tau; let open = 0.55 + 0.35 * f.a.x + 0.12 * sin(time * 0.8);
    let petal = pow(abs(cos(n * t * 0.5)), 0.35 + 0.9 * f.a.y); let edge = select(sqrt(u.y), 1.0, u.w < 0.45);
    let r = petal * edge * (1.0 - 0.24 * layer);
    let up = r * r * open * (0.6 + 0.55 * layer) - 0.32 + 0.10 * sin(n * t + f.a.z * tau) * r;
    return spinZ(vec3f(r * cos(t), r * sin(t), up), layer * pi / n);
}
fn galaxy(f: Figure, u: vec4f, time: f32) -> vec3f {
    let r = pow(u.x, 0.85); let arm = floor(u.y * f32(f.folds)) / f32(f.folds) * tau;
    let off = u.zw - 0.5; let blur = off * off * 4.0 * sign(off);
    let t = arm + r * (2.0 + 4.0 * f.a.x) + blur.x * (0.25 + 0.25 * f.a.z) - time * f.pace * 0.35 / (0.35 + r);
    return spinX(vec3f(cos(t) * r * 1.55, blur.y * 0.30 * (1.2 - r), sin(t) * r * 1.55), 0.45 + 0.5 * f.a.y);
}
fn helix(f: Figure, u: vec4f, time: f32) -> vec3f {
    var x = (u.x - 0.5) * 5.6; let strands = f32(2 + f.folds % 3); let id = floor(u.y * strands) / strands * tau;
    var r = 0.42 + 0.18 * f.a.y * sin(x * 2.0 + f.a.z * tau + time * 0.5);
    if (u.z < 0.25) { x = floor(x / 0.21) * 0.21; r *= u.w; }
    let t = x * (1.6 + 2.2 * f.a.x) + id + time * f.pace * 0.7;
    return vec3f(x, r * cos(t), r * sin(t)) + fuzz(u.wy, u.z, 0.05);
}
fn comets(f: Figure, u: vec4f, time: f32) -> vec3f {
    let id = floor(u.x * f32(2 + f.folds % 5));
    let t = time * (0.55 + 0.25 * abs(f.pace)) + id * 2.399 + f.seed - u.y * u.y * 0.9;
    let k = fract(f.a + id * 0.618);
    let p = sin(t * (1.0 + k.xyz * 1.4) + k.yzw * tau) + 0.4 * sin(t * (2.3 + k.zxy) + k.wxy * tau);
    return p * vec3f(1.70, 0.62, 0.70) + ball(u.zw) * (0.02 + 0.10 * u.y);
}
fn tornado(f: Figure, u: vec4f, time: f32) -> vec3f {
    let h = u.x; let r = 0.08 + (0.45 + 0.4 * f.a.x) * pow(h, 1.4) * (0.8 + 0.2 * u.z);
    let t = u.y * tau * select(1.0, 0.12, u.w < 0.6) + floor(u.z * f32(f.folds)) / f32(f.folds) * tau
        + h * (4.0 + 6.0 * f.a.y) - time * f.pace * 2.2 / (0.5 + r);
    // На вертикальном экране длинная сторона — ось x.
    return vec3f(h * 3.8 - 1.9, r * cos(t) + 0.16 * sin(h * 4.0 + time * 1.1), r * sin(t));
}
fn rings(f: Figure, u: vec4f, time: f32) -> vec3f {
    if (u.w < 0.12) { return ball(u.yz) * 0.20; }
    let id = floor(u.x * f32(2 + f.folds % 5));
    let t = u.y * tau; let k = fract(f.a.x + id * 0.618);
    let p = vec3f(cos(t), 0.0, sin(t)) * (1.0 - 0.13 * id + (u.z - 0.5) * 0.07);
    return spinY(spinX(p, time * f.pace * (0.5 + k) + k * tau), k * tau + time * 0.2);
}
// Рёбра четырёхмерного куба, который поворачивается сразу в трёх плоскостях.
fn tesseract(f: Figure, u: vec4f, time: f32) -> vec3f {
    let pick = i32(u.x * 4096.0);
    var v = select(vec4f(-1.0), vec4f(1.0), (vec4i(pick) & vec4i(4, 8, 16, 32)) != vec4i(0));
    v[pick & 3] = u.y * 2.0 - 1.0;
    let t = time * f.pace * (0.5 + f.a.xyz) + f.b.xyz * tau; let c = cos(t); let s = sin(t);
    v = vec4f(v.x * c.x - v.w * s.x, v.y, v.z, v.x * s.x + v.w * c.x);
    v = vec4f(v.x, v.y * c.y - v.w * s.y, v.z, v.y * s.y + v.w * c.y);
    v = vec4f(v.x, v.y * c.z - v.z * s.z, v.y * s.z + v.z * c.z, v.w);
    return v.xyz * 1.45 / (2.9 - v.w) + fuzz(u.zw, u.w, 0.018);
}
fn lattice(f: Figure, u: vec4f, time: f32) -> vec3f {
    let n = f32(3 + f.folds % 4); let axis = min(i32(fract(u.w * 37.0) * 3.0), 2);
    var p = floor(u.xyz * n) / (n - 1.0);
    if (u.w > 0.25) { p[axis] = fract(u[axis] * 91.7 + u.w * 13.0); }
    p = p * 2.0 - 1.0;
    let round = normalize(p + 1e-4) * max(abs(p.x), max(abs(p.y), abs(p.z)));
    p = mix(p * 0.74, round, smoothstep(0.25, 0.75, f.a.x));
    return p + (0.05 + 0.12 * f.a.y) * sin(p.yzx * (2.0 + 3.0 * f.a.z) + time * f.pace * 2.0 + f.b.x * tau) + fuzz(u.yz, u.w, 0.014);
}
fn gyroid(f: Figure, u: vec4f, time: f32) -> vec3f {
    var p = ball(u.xy) * pow(u.z, 0.34); let shift = f.b.xyz * tau + time * f.pace * vec3f(0.5, 0.3, 0.4); let often = 3.2 + 3.0 * f.a.x;
    for (var i = 0; i < 4; i++) {
        let q = p * often + shift; let s = sin(q); let c = cos(q);
        let g = dot(s, c.yzx) - (f.a.y - 0.5) * 0.9;
        let slope = c * c.yzx - s * s.zxy;
        p -= slope * g / max(dot(slope, slope), 0.25) / often;
    }
    return p * 1.02;
}
fn braid(f: Figure, u: vec4f, time: f32) -> vec3f {
    let strands = f32(3 + f.folds); let id = floor(u.y * strands); let way = select(-1.0, 1.0, u.z < 0.5); let t = u.x * tau;
    let around = (id / strands) * tau + way * f32(f.turns) * t + time * f.pace * 1.2 * way;
    let r = (0.24 + 0.16 * f.a.x) * (1.0 + 0.22 * f.a.y * sin(f32(f.turns) * t + time * 1.5));
    let wide = 0.72 + r * cos(around);
    return vec3f(wide * cos(t), wide * sin(t), r * sin(around)) + fuzz(u.xw, u.w, 0.02);
}
fn globe(f: Figure, u: vec4f, time: f32) -> vec3f {
    let outer = u.z < 0.68; let way = select(-1.0, 1.0, outer); let y = sin((u.x - 0.5) * pi); let strands = f32(4 + f.folds);
    let t = floor(u.y * strands) / strands * tau + way * (y * (1.0 + 4.0 * f.a.x) + time * f.pace * 1.1);
    let r = select(0.5, 0.98, outer) * (1.0 + (0.08 + 0.16 * f.a.y) * sin(f32(f.turns) * 1.5 * y * pi + f.b.x * tau + time * 2.0));
    let flat_ = sqrt(max(1.0 - y * y, 0.0));
    return vec3f(flat_ * cos(t), y, flat_ * sin(t)) * r + fuzz(u.xw, u.w, 0.018);
}
`;
