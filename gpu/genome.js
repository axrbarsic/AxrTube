// Сцена как программа: основа и до шести преобразований подряд. Двойник для процессора — js/genome.js, числа обязаны совпадать.
export const genome = /* wgsl */`
struct Step { head: vec4f, a: vec4f, b: vec4f };            // head: вид, ось, скорость, соль
struct Gene {
    base: vec4f,                                           // вид основы и на сколько ступеней разбита каждая координата
    a: vec4f, b: vec4f, c: vec4f,
    fit: vec4f,                                            // середина и масштаб
    form: vec4f,                                           // вытянутость, порядок осей, когда родилась, сколько преобразований
    steps: array<Step, 6>,
};
const tau = 6.2831853;

fn turn2(p: vec2f, t: f32) -> vec2f { let c = cos(t); let s = sin(t); return vec2f(p.x * c - p.y * s, p.x * s + p.y * c); }
fn ball(u: vec2f) -> vec3f {
    let z = u.y * 2.0 - 1.0; let r = sqrt(max(1.0 - z * z, 0.0)); let t = u.x * tau;
    return vec3f(r * cos(t), z, r * sin(t));
}
fn order(p: vec3f, axis: i32) -> vec3f { if (axis == 1) { return p.yzx; } if (axis == 2) { return p.zxy; } return p; }
fn restore(p: vec3f, axis: i32) -> vec3f { if (axis == 1) { return p.zxy; } if (axis == 2) { return p.yzx; } return p; }
fn stairs(x: f32, n: f32) -> f32 { return select(x, (floor(x * n) + 0.5) / n, n > 0.5); }
fn superform(t: f32, m: f32, n: vec3f) -> f32 {
    let x = pow(abs(cos(m * t / 4.0)), n.y) + pow(abs(sin(m * t / 4.0)), n.z);
    return clamp(pow(max(x, 1e-4), -1.0 / n.x), 0.15, 1.8);
}

fn root(g: Gene, u: vec3f, t: f32) -> vec3f {
    let q = vec3f(stairs(u.x, g.base.y), stairs(u.y, g.base.z), stairs(u.z, g.base.w)); let s = q.x * tau;
    switch (i32(g.base.x)) {
        case 0: { return (q * 2.0 - 1.0) * (0.4 + g.a.xyz); }
        case 1: { return ball(q.xy) * mix(1.0, pow(q.z, 0.4), g.a.x); }
        case 2: { let r = (0.12 + 0.4 * g.a.x) * mix(1.0, sqrt(q.z), g.a.y); let v = q.y * tau + floor(g.a.z * 5.0) * s; let far = 0.75 + r * cos(v);
            return vec3f(far * cos(s), far * sin(s), r * sin(v)); }
        case 3: { let h = q.y * 2.0 - 1.0; let r = mix(g.a.x, g.a.y, q.y) + g.a.z * h * h; return vec3f(h * 1.4, r * cos(s), r * sin(s)) * mix(1.0, sqrt(q.z), g.a.w); }
        case 4: { let k = 1.0 + floor(g.a.xyz * 6.0); let o = 1.0 + floor(g.b.xyz * 9.0);
            return sin(k * s + g.c.xyz * tau + t * 0.2) + 0.5 * g.a.w * sin(o * s + g.c.zxy * tau); }
        case 5: { let p = asin(clamp(q.y * 2.0 - 1.0, -1.0, 1.0)); let r = superform(s - 3.14159, 2.0 + floor(g.a.x * 9.0), 0.35 + g.b.xyz * 2.6);
            let e = superform(p, 1.0 + floor(g.a.y * 7.0), 0.6 + g.c.xyz * 2.6); return vec3f(r * cos(s) * e * cos(p), r * sin(s) * e * cos(p), e * sin(p)) * mix(1.0, q.z, g.a.w * 0.5); }
        case 6: { let d = ball(q.xy); let v = acos(clamp(d.y, -1.0, 1.0)); let n = 1.0 + floor(g.a.xyz * 8.0);
            return d * (0.65 + 0.4 * sin(n.x * s + g.b.x * tau + t * 0.3) * sin(n.y * v) + 0.25 * g.a.w * cos(n.z * v - n.x * s)) * mix(1.0, q.z, g.b.w * 0.5); }
        case 7: { let r = pow(q.x, 0.4 + g.a.x); let arms = 1.0 + floor(g.a.y * 7.0); let v = floor(q.y * arms) / arms * tau + r * (2.0 + 12.0 * g.a.z) + q.z * g.a.w;
            return vec3f(r * cos(v), r * sin(v), (g.b.x - 0.5) * 2.0 * r * r + (q.z - 0.5) * g.b.y * 0.5); }
        default: { let k = 1.0 + floor(g.a.xyz * 5.0); let o = 1.0 + floor(g.b.xyz * 5.0); let p = sin(k * s + g.c.xyz * tau);
            return p + (q.y - 0.5) * (0.4 + 1.6 * g.a.w) * cos(o * s + g.c.yzx * tau + t * 0.3); }
    }
}

fn change(p0: vec3f, o: Step, h: f32, t: f32, voice: f32) -> vec3f {
    let axis = i32(o.head.y); let time = t * o.head.z; let a = o.a; let b = o.b; let live = 0.7 + 0.6 * voice;
    var p = order(p0, axis); let r = length(p);
    switch (i32(o.head.x)) {
        case 0: { p = vec3f(p.x, turn2(p.yz, p.x * (a.x - 0.5) * 9.0 * live + time)); }
        case 1: { p += (0.08 + 0.34 * a.w) * live * sin(p.yzx * (1.0 + 5.0 * a.xyz) + b.xyz * tau + time * vec3f(1.0, 1.3, 0.8)); }
        case 2: { p = abs(p) - (0.15 + 0.6 * a.xyz); p = vec3f(turn2(p.xy, b.x * tau + time * 0.3), p.z); p = vec3f(p.x, turn2(p.yz, b.y * tau)); }
        case 3: { let n = 2.0 + floor(a.x * 9.0); let k = floor(h * n * 2.0); let mirror = select(1.0, -1.0, fract(k * 0.5) > 0.25);
            p = vec3f(turn2(vec2f(p.x + a.y * 1.2, p.y * mirror), floor(k * 0.5) / n * tau + time * 0.4), p.z * mix(1.0, mirror, step(0.5, a.z))); }
        case 4: { let c = p - (a.xyz - 0.5) * 0.9; p = c * (0.25 + 0.6 * a.w) / (dot(c, c) + 0.10 + 0.25 * b.x); }
        case 5: { p *= 1.0 + (0.12 + 0.35 * a.x) * live * sin(r * (3.0 + 12.0 * a.y) - time * 3.0 + b.x * tau); }
        case 6: { p = vec3f(turn2(p.xy, (a.x - 0.5) * 10.0 * live * exp(-dot(p.xy, p.xy) * (0.5 + 2.5 * a.y)) + time * 0.5), p.z); }
        case 7: { let n = 2.0 + floor(a.x * 6.0); let k = floor(h * n); let v = k / n * tau + time * 0.5; let small = 0.28 + 0.4 * a.y;
            p = vec3f(turn2(p.xy, k * b.x * tau), p.z) * small;
            p += select(vec3f(cos(v), sin(v), (a.w - 0.5) * sin(v * 2.0)) * (0.6 + 0.6 * a.w), vec3f((k - 0.5 * (n - 1.0)) * 1.5 * small, 0.3 * sin(v), 0.3 * cos(v)), a.z > 0.5); }
        case 8: { let v = p.x * (a.x - 0.5) * 3.6 * live + 0.2 * sin(time); p = vec3f(turn2(vec2f(p.x * 0.6, p.y + 0.5), v), p.z); }
        case 9: { let n = 2.0 + floor(a.x * 6.0); p *= mix(1.0, (floor(r * n) + 0.5) / n / max(r, 0.05), 0.6 + 0.4 * a.y); }
        case 10: { let k = 1.0 + 2.2 * a.xyz; let e = vec3f(sin(k.x * p.y + b.x * tau) - cos(k.y * p.x + time * 0.4), sin(k.y * p.z + b.y * tau) - cos(k.z * p.y), sin(k.z * p.x + b.z * tau) - cos(k.x * p.z));
            p = mix(p, e * 0.8, 0.45 + 0.55 * a.w); }
        case 11: { p = vec3f(turn2(p.xy, a.x * tau + time * 0.3), p.z); p = vec3f(p.x, turn2(p.yz, a.y * tau)) * (0.45 + 1.1 * b.xyz); p.x += (a.z - 0.5) * p.y * 1.4; }
        case 12: { let k = 2.4 + 4.0 * a.x; let move_ = b.xyz * tau + time * 0.6;
            for (var i = 0; i < 3; i++) { let q = p * k + move_; let s = sin(q); let c = cos(q); let slope = c * c.yzx - s * s.zxy;
                p -= slope * (dot(s, c.yzx) - (a.y - 0.5)) / max(dot(slope, slope), 0.3) / k; } }
        case 13: { var x = h; let n = 3.0 + floor(a.x * 4.0); let small = 0.36 + 0.2 * a.y;
            for (var i = 0; i < 4; i++) { x = fract(x * 7.31 + 0.137) ; let k = floor(x * n); x = fract(x * n); let v = k / n * tau + time * 0.2 + b.x;
                p = vec3f(turn2(p.xy, b.y * 2.0), p.z) * small + vec3f(cos(v), sin(v), (a.z - 0.5) * 2.0 * cos(k * 2.4)) * (1.0 - small); } }
        default: { let cube = max(abs(p.x), max(abs(p.y), abs(p.z))); let star = abs(p.x) + abs(p.y) + abs(p.z);
            p *= mix(r / max(cube, 0.05), r / max(star, 0.05) * 1.4, a.x) * (0.8 + 0.4 * a.y); }
    }
    return restore(p, axis);
}

fn grow(g: Gene, u: vec4f, h: vec4f, now: f32, voice: f32) -> vec3f {
    let t = now - g.form.z; var p = root(g, u.xyz, t);
    for (var i = 0; i < i32(g.form.w); i++) {
        let o = g.steps[i];
        p = change(p, o, fract(h[i & 3] * (1.0 + 16.0 * f32(i / 4)) + o.head.w), t, voice);
        p /= max(1.0, length(p) / 4.0);
    }
    p = order(p - g.fit.xyz, i32(g.form.y)) * g.fit.w * vec3f(g.form.x, 1.0, 1.0);
    return p / max(1.0, length(p) / 5.0) + ball(h.xy) * h.z * h.z * g.c.w * 0.05;
}
`;
