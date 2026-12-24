// Танец превращения: поверхность волной раскрывается в поток, поток закручивается, собирается в светящиеся нити и сплетает новое тело.
// Числа танца каждый раз новые, их придумывает js/dance.js.
export const dance = /* wgsl */`
fn step_(n: i32) -> f32 { return feed[DANCE + n]; }
// Во что сплетаются нити посреди пути. c от -0.5 до 0.5 — какая нить, a — место вдоль неё.
fn weave(c: f32, a: f32, shift: f32, odd: f32) -> vec3f {
    let kind = step_(16); let size = step_(6) * select(1.0, 0.85, kind == 2.0); let petal = sin(step_(10) * a + shift);
    if (kind == 1.0) {
        // Клубок: каждая нить — орбита со своим наклоном.
        let r = size * (1.12 + 0.35 * step_(11) * petal) + odd * 0.05; let e = c * 3.14159 * (1.0 + step_(13)); let f = c * step_(14) * 1.5 + feed[7] * 0.4;
        let q = vec3f(cos(a) * r, sin(a) * r * cos(e), sin(a) * r * sin(e)); return vec3f(q.x * cos(f) - q.y * sin(f), q.x * sin(f) + q.y * cos(f), q.z);
    }
    if (kind == 2.0) {
        // Вихревое кольцо или узел: нити обвивают замкнутую кривую.
        let D = vec4f(step_(17), step_(18), 0.0, 0.0); let C = vec4f(size * 0.95, select(0.0, size * 0.42, D.y > 0.0), 0.0, 0.0); let b = (c + 0.5) * 6.28319;
        let at = twine(b, C, D); let way = normalize(twine(b + 0.01, C, D) - twine(b - 0.01, C, D));
        let side = normalize(cross(way, vec3f(0.13, 1.0, 0.07))); let up = cross(side, way);
        let r = size * select(0.42, 0.24, D.y > 0.0) * (1.0 + step_(11) * 0.8 * petal);
        return at + (side * cos(a) + up * sin(a)) * r + way * 0.12 * sin(a * 2.0 + shift);
    }
    // Полый кокон с лепестками: кольца стоят волной, каждое чуть повёрнуто против соседнего.
    let middle = c * 2.6; let r = size * (1.0 + step_(11) * 0.7 * petal) * (0.66 + 0.42 * sin(middle * 2.1 + step_(15) * 1.7 + feed[7] * 0.6)) + odd * 0.04;
    return vec3f(middle * (1.0 + step_(13)) + (0.04 + 0.2 * step_(11)) * cos(step_(10) * a + shift) + 0.22 * sin(a + shift * 0.7), r * cos(a), r * sin(a));
}
struct Way { at: vec3f, part: f32, arc: f32, spark: f32 };
// a — место на прежнем теле, b — на новом, queue — очередь вдоль оси танца.
fn travel(a: vec3f, b: vec3f, queue: f32, v: vec4f) -> Way {
    let q = tilt(); let one = turned(q, a); let two = turned(q, b); let spread = step_(5);
    // Волна идёт вдоль оси танца: один край уже стал новым, другой ещё прежний.
    let lag = clamp(queue + (v.x - 0.5) * 0.05, 0.0, 1.0);
    let t = clamp(w.phase * (1.0 + spread) - spread * lag, 0.0, 1.0); let part = t * t * t * (t * (t * 6.0 - 15.0) + 10.0); let arc = smoothstep(0.0, 0.36, t) * smoothstep(1.0, 0.64, t);
    var p = mix(one, two, part); let r = length(p.yz); var a_ = atan2(p.z, p.y + 1e-6);
    // Тело расслаивается на нити-кольца. Нить у частицы одна на весь путь, и летит частица вдоль неё, поэтому нити не рвутся и не мажутся.
    let count = step_(7); let near = floor(queue * count); let odd = select(1.0, -1.0, step_(11) > 0.28 && (i32(near) & 1) == 1);
    a_ += 6.28319 * step_(4) * odd * part + (v.z - 0.5) * select(2.6, 5.6, step_(16) == 2.0) * arc * arc;
    let c = (near + 0.5 + (v.y - 0.5) * (1.0 - step_(8))) / count - 0.5; let shift = near / count * step_(14) * 2.0 + feed[7] * 0.5 + step_(15);
    p = mix(vec3f(p.x, r * cos(a_), r * sin(a_)), weave(c, a_, shift, odd) + (v.zxy - 0.5) * 0.025, arc * step_(9));
    p += wind(p * 0.55 + step_(15), feed[7] * 0.8) * 0.07 * arc;
    // По нитям бегут огоньки.
    let run = 0.5 + 0.5 * sin(a_ * 3.0 - feed[7] * 7.0 + near * 2.4);
    return Way(turned(vec4f(-q.xyz, q.w), p), part, arc, arc * run * run * run * run);
}
// Пока тело течёт, его поверхность известна только по густоте: нормаль смотрит туда, где пусто.
fn slope(p: vec3f, old: vec3f) -> vec3f {
    let e = CELL * 1.3; let g = vec3f(thick(p - vec3f(e, 0.0, 0.0)) - thick(p + vec3f(e, 0.0, 0.0)), thick(p - vec3f(0.0, e, 0.0)) - thick(p + vec3f(0.0, e, 0.0)), thick(p - vec3f(0.0, 0.0, e)) - thick(p + vec3f(0.0, 0.0, e)));
    return normalize(g + old * 0.05 + 1e-5);
}
`;
