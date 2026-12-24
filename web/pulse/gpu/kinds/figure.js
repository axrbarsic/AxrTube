// Фигура из деталей: точное место частицы на поверхности и точная нормаль. Числа деталей готовит js/figures/kit.js.
export const figure = /* wgsl */`
struct Skin { at: vec3f, normal: vec3f, shine: f32 };
const PARTS = ${64}; const WORDS = 24; const FIRST = 416;
fn part4(o: i32, n: i32) -> vec4f { let i = o + n * 4; return vec4f(feed[i], feed[i + 1], feed[i + 2], feed[i + 3]); }
fn turned(q: vec4f, v: vec3f) -> vec3f { let t = 2.0 * cross(q.xyz, v); return v + q.w * t + cross(q.xyz, t); }
// Многоугольник вместо круга.
fn facet(a: f32, sides: f32) -> f32 {
    if (sides < 2.5) { return 1.0; }
    let step_ = 6.28319 / sides; return cos(step_ * 0.5) / cos(fract(a / step_) * step_ - step_ * 0.5);
}

fn super_(a: f32, m: f32, n: vec3f) -> f32 { let q = m * a * 0.25; return min(pow(pow(abs(cos(q)) + 1e-6, n.y) + pow(abs(sin(q)) + 1e-6, n.z) + 1e-6, -1.0 / n.x), 6.0); }
// Торический узел с биением радиуса.
fn twine(b: f32, C: vec4f, D: vec4f) -> vec3f {
    let r = C.x * (1.0 + select(0.0, 0.25 * sin(b * D.z), D.z > 0.5)) + C.y * cos(D.y * b); return vec3f(r * cos(D.x * b), C.y * sin(D.y * b), r * sin(D.x * b));
}

// s — вокруг, h — вдоль. У точёных деталей h меньше 0 и больше 1 — это донышко и крышка, поэтому нормаль везде считается одинаково.
fn shell(A: vec4f, B: vec4f, C: vec4f, D: vec4f, rough: f32, s: f32, h: f32) -> vec3f {
    let a = s * 6.28319;
    if (A.w == 3.0) {
        let end = C.xyz + D.z * vec3f(sin(w.time * 0.9 + A.x * 5.0), sin(w.time * 1.3 + A.z * 4.0), cos(w.time * 1.1 + A.y * 5.0));
        let spine = mix(mix(A.xyz, B.xyz, h), mix(B.xyz, end, h), h); let way = normalize(mix(B.xyz - A.xyz, end - B.xyz, h) + 0.00001);
        let side0 = normalize(cross(way, select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(way.y) > 0.92))); let up0 = cross(side0, way);
        let side = side0 * cos(D.w) + up0 * sin(D.w); let up = cross(side, way);
        let r = (mix(B.w, C.w, h) + D.y * sin(h * 3.14159)) * sqrt(clamp(min(h, 1.0 - h) * 30.0, 0.0, 1.0));
        return spine + (side * cos(a) + up * sin(a) * D.x) * r;
    }
    if (A.w == 4.0) {
        // Суперформула вокруг и вдоль.
        let b = (h - 0.5) * 3.14159; let r1 = super_(a, D.x, D.yzw); let r2 = super_(b, rough, D.yzw);
        return vec3f(r1 * cos(a) * r2 * cos(b) * C.x, r2 * sin(b) * C.y, r1 * sin(a) * r2 * cos(b) * C.x * C.w);
    }
    if (A.w == 5.0) {
        let b = h * 6.28319; let at = twine(b, C, D); let way = normalize(twine(b + 0.01, C, D) - twine(b - 0.01, C, D));
        let side = normalize(cross(way, vec3f(cos(D.y * b) * cos(D.x * b), sin(D.y * b), cos(D.y * b) * sin(D.x * b)) + 0.0001)); let up = cross(side, way);
        let r = C.z * (1.0 + select(0.0, 0.45 * sin(b * D.w), D.w > 0.5));
        return at + (side * cos(a) + up * sin(a) * C.w) * r;
    }
    if (A.w == 2.0) {
        let b = h * 6.28319 * C.z; let e = vec3f(cos(b), 0.0, sin(b)); let c = a + b * D.z;
        let r = C.y * facet(a, D.x) * (1.0 + select(0.0, 0.7 * smoothstep(-0.25, 0.25, sin(h * D.w * 6.28319)), D.w > 0.5));
        return e * (C.x + r * cos(c)) - vec3f(0.0, r * sin(c) * C.w, 0.0);
    }
    var r = 0.0; var y = 0.0; let turn = a + D.z * h + select(0.0, 0.785398, D.x == 4.0);
    if (A.w == 1.0) {
        let q = mix(C.y, 1.0, clamp(h, 0.0, 1.0)); r = C.x * sqrt(max(1.0 - q * q, 0.0)) * (1.0 + select(0.0, 0.07 * cos(a * D.w), D.w > 0.5)); y = q * C.z;
        if (h < 0.0) { r *= 1.0 + h; }
    } else {
        let t = clamp(h, 0.0, 1.0); r = mix(C.x, C.y, t) + D.y * sin(t * 3.14159); y = t * C.z;
        if (h > 1.0) { r *= 2.0 - h; } else if (h < 0.0) { r *= 1.0 + h; }
        if (D.w > 0.5) { y += smoothstep(0.985, 1.0, h) * step(h, 1.12) * 0.035 * smoothstep(-0.1, 0.1, sin(a * D.w)); }
    }
    r *= facet(a, D.x) * (1.0 + rough * (sin(a * 3.0 + y * 9.0 + A.x * 7.0) + 0.7 * sin(a * 7.0 - y * 17.0) + 0.5 * sin(a * 13.0 + y * 31.0)));
    return vec3f(cos(turn) * r, y + rough * 0.12 * sin(a * 5.0 + r * 20.0), sin(turn) * r * C.w);
}

// Искривление пространства фигуры, размер и середина после него. Двойник — js/figures/warp.js.
fn warp(p: vec3f, o: i32) -> vec3f {
    let A = w.s[o + 9]; let B = w.s[o + 10]; let C = w.s[o + 11]; let D = w.s[o + 12]; let a = atan2(p.z, p.x + 1e-6);
    let r = length(p.xz) * exp(A.x * sin(A.y * p.y + A.z)) * (1.0 + A.w * p.y / 1.3) * (1.0 + B.x * cos(B.y * a + B.z * p.y)); let t = a + C.z * p.y;
    return (vec3f(r * cos(t) + C.w * p.y * p.y, p.y + B.w * r * r + C.x * r * cos(C.y * a), r * sin(t)) + D.yzw) * D.x;
}

fn skin(scene: i32, u: vec4f, v: vec4f) -> Skin {
    let base = FIRST + (scene - 1) * PARTS * WORDS; var low = 0; var high = PARTS - 1;
    for (var k = 0; k < 6; k++) { let mid = (low + high) / 2; if (feed[base + mid * WORDS + 23] < u.x) { low = mid + 1; } else { high = mid; } }
    let o = base + min(low, PARTS - 1) * WORDS; let A = part4(o, 0); let B = part4(o, 1); let C = part4(o, 2); let D = part4(o, 3); let E = part4(o, 4); let F = part4(o, 5);
    var s = u.y; var h = u.z; var lid = 0.0; if (A.w == 4.0) { h = 0.5 + asin(clamp(2.0 * u.z - 1.0, -0.999, 0.999)) / 3.14159; }
    if (A.w == 0.0) {
        // Бок, крышка и донышко получают частицы по площади.
        let side = (C.x + C.y + abs(D.y)) * length(vec2f(C.z, C.x - C.y)); let top = C.y * C.y; let bottom = C.x * C.x; let pick = fract(v.y * 17.3) * (side + top + bottom);
        if (pick < top) { lid = 1.0; h = 2.0 - sqrt(u.z); } else if (pick < top + bottom) { lid = -1.0; h = sqrt(u.z) - 1.0; }
        else { let d = C.y - C.x; if (abs(d) > 0.001) { h = (sqrt(C.x * C.x + (C.y * C.y - C.x * C.x) * u.z) - C.x) / d; } }
    }
    // Немногие частицы собираются на рёбра и пояса. Больше нельзя: тело превращается в плоский чертёж.
    let line = fract(v.z * 7.7 + v.y * 3.1); var isEdge = 0.0;
    if (F.y > 0.5 && line < 0.015) { s = floor(s * F.y) / F.y; isEdge = 1.0; }
    else if (F.x > 0.5 && line < 0.035 && lid == 0.0) { h = clamp(round(h * F.x) / F.x, 0.004, 0.996); isEdge = 1.0; }
    let e = 0.004; let back = select(e, -e, h > 0.99 && lid == 0.0);
    let p = shell(A, B, C, D, E.w, s, h);
    let ds = shell(A, B, C, D, E.w, s + e, h) - shell(A, B, C, D, E.w, s - e, h); let dh = (shell(A, B, C, D, E.w, s, h + back) - p) * sign(back);
    var n = cross(dh, ds); n = n / max(length(n), 1e-9); var at = p;
    if (A.w != 3.0) { at = turned(B, p) + A.xyz; n = turned(B, n); }
    let one = u.w * E.x; let flip = select(1.0, -1.0, E.y > 0.5 && fract(one) < 0.5); at.z *= flip; n.z *= flip;
    let a = floor(one) / max(E.x, 1.0) * 6.28319 + E.z * w.time; let c = cos(a); let k = sin(a);
    at = vec3f(at.x * c - at.z * k, at.y, at.x * k + at.z * c); n = vec3f(n.x * c - n.z * k, n.y, n.x * k + n.z * c);
    // Поверхность гнётся вместе с пространством, нормаль — по двум касательным.
    let t1 = normalize(cross(n, select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(n.y) > 0.8)) + 1e-6); let t2 = cross(n, t1); let o1 = scene * 16;
    let bent = warp(at, o1); n = cross(warp(at + t1 * 0.004, o1) - bent, warp(at + t2 * 0.004, o1) - bent); n = n / max(length(n), 1e-9); at = bent;
    // Окна: горят не все.
    let cell = vec2f(s * F.y, h * F.x); let hole = abs(fract(cell) - 0.5); let isLit = fract(sin(dot(floor(cell), vec2f(12.9, 78.2)) + floor(one) * 3.7 + f32(low)) * 43758.5) > 0.45;
    let shine = select(0.0, 1.0, F.z > 0.5 && lid == 0.0 && isLit && isEdge == 0.0 && hole.x < 0.17 && hole.y < 0.24);
    // Вверх, влево, к нам.
    return Skin(vec3f(at.y, -at.z, -at.x), vec3f(n.y, -n.z, -n.x), shine * 1.5 + isEdge * 0.16);
}
`;
