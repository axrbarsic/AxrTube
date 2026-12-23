// Настоящая жидкость: несжимаемое течение на сетке (метод Стэма), частицы несёт потоком. Струи бьют из случайных мест.
const W = 128, H = 280, CELLS = W * H, X = W / 8, Y = H / 8;
const smooth_ = Array.from({ length: 8 }, () => [['even', X, Y], ['odd', X, Y]]).flat();
export const fluid = { count: 260_000, light: 1.1, isFlat: true, grids: [CELLS * 16, CELLS * 16],
    runs: [['push', X, Y], ['whirl', X, Y], ['gather', X, Y], ...smooth_, ['settle', X, Y], ['drift', 1016]], code: /* wgsl */`
// xy — скорость в клетках за секунду, z — давление, w — завихрение или расхождение.
@group(0) @binding(3) var<storage, read_write> a: array<vec4f>;
@group(0) @binding(4) var<storage, read_write> b: array<vec4f>;
const G = vec2i(${W}, ${H});
fn cell(q: vec2i) -> u32 { let c = (q % G + G) % G; return u32(c.y * G.x + c.x); }
fn flow(q: vec2f) -> vec4f {
    let p = q - 0.5; let c = vec2i(floor(p)); let f = fract(p);
    return mix(mix(a[cell(c)], a[cell(c + vec2i(1, 0))], f.x), mix(a[cell(c + vec2i(0, 1))], a[cell(c + vec2i(1, 1))], f.x), f.y);
}
fn near(p: vec2f) -> vec2f { let g = vec2f(G); return p - g * round(p / g); }

// Струя: место, направление, радиус, закрутка. Старая и новая считаются отдельно и смешиваются готовыми, иначе на переходе она бы заметалась.
struct Jet { at: vec2f, way: vec2f, r: f32, twist: f32 };
fn jetOf(scene: i32, n: i32) -> Jet {
    let j = w.s[scene * 16 + n * 2]; let k = w.s[scene * 16 + n * 2 + 1]; let turn = j.z * 6.2832 + sin(w.time * k.w + k.y * 6.3) * 1.4;
    return Jet(j.xy * vec2f(G) + vec2f(sin(w.time * k.x + k.y * 6.3), cos(w.time * k.x * 0.7 + k.z * 6.3)) * j.w * 30.0, vec2f(cos(turn), sin(turn)), 5.0 + 16.0 * k.z, (k.y - 0.5) * 2.0);
}
fn jet(n: i32) -> Jet {
    let a = jetOf(1, n); let b = jetOf(2, n); let t = smoothstep(0.0, 1.0, w.phase);
    return Jet(mix(a.at, b.at, t), mix(a.way, b.way, t), mix(a.r, b.r, t), mix(a.twist, b.twist, t));
}

@compute @workgroup_size(8, 8) fn push(@builtin(global_invocation_id) q: vec3u) {
    let p = vec2f(q.xy) + 0.5; let o = cell(vec2i(q.xy)); let g = vec2f(G);
    let here = a[o]; let old = flow(p - here.xy * w.dt); var v = old.xy * exp(-w.dt * num(15).x);
    for (var n = 0; n < 7; n++) {
        let j = jet(n); let gap = near(p - j.at);
        // Сила идёт за ритмом.
        v += (j.way * (0.5 + 1.7 * band(f32(n) / 6.0)) + vec2f(-gap.y, gap.x) / j.r * j.twist) * exp(-dot(gap, gap) / (j.r * j.r)) * num(15).y * w.dt;
    }
    let gap = near(p - num(14).xy * g); let far = length(gap); let front = (far - w.sinceShock * 150.0) / 22.0;
    v += gap / max(far, 1.0) * exp(-front * front) * w.shock * exp(-w.sinceShock * 2.5) * 700.0 * w.dt;
    b[o] = select(vec4f(v * min(1.0, 420.0 / max(length(v), 1.0)), here.z * 0.8, 0.0), vec4f(0.0), w.isNew != 0);
}
@compute @workgroup_size(8, 8) fn whirl(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c); let r = vec2i(1, 0); let u = vec2i(0, 1);
    a[o] = vec4f(b[o].xyz, 0.5 * (b[cell(c + r)].y - b[cell(c - r)].y - b[cell(c + u)].x + b[cell(c - u)].x));
}
// Поддерживает вихри, которые сетка размывает, и считает, где поток сжат.
@compute @workgroup_size(8, 8) fn gather(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c); let r = vec2i(1, 0); let u = vec2i(0, 1);
    let l = a[cell(c - r)]; let e = a[cell(c + r)]; let d = a[cell(c - u)]; let t = a[cell(c + u)];
    let grow = 0.5 * vec2f(abs(e.w) - abs(l.w), abs(t.w) - abs(d.w)); let n = grow / (length(grow) + 0.01);
    b[o] = vec4f(a[o].xy + vec2f(n.y, -n.x) * a[o].w * num(15).z * w.dt, a[o].z, 0.5 * (e.x - l.x + t.y - d.y));
}
@compute @workgroup_size(8, 8) fn even(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c);
    a[o] = vec4f(b[o].xy, 0.25 * (b[cell(c + vec2i(1, 0))].z + b[cell(c - vec2i(1, 0))].z + b[cell(c + vec2i(0, 1))].z + b[cell(c - vec2i(0, 1))].z - b[o].w), b[o].w);
}
@compute @workgroup_size(8, 8) fn odd(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c);
    b[o] = vec4f(a[o].xy, 0.25 * (a[cell(c + vec2i(1, 0))].z + a[cell(c - vec2i(1, 0))].z + a[cell(c + vec2i(0, 1))].z + a[cell(c - vec2i(0, 1))].z - a[o].w), a[o].w);
}
@compute @workgroup_size(8, 8) fn settle(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c);
    let slope = 0.5 * vec2f(b[cell(c + vec2i(1, 0))].z - b[cell(c - vec2i(1, 0))].z, b[cell(c + vec2i(0, 1))].z - b[cell(c - vec2i(0, 1))].z);
    a[o] = vec4f(b[o].xy - slope, b[o].zw);
}
@compute @workgroup_size(256) fn drift(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let v = luck(id); let u = fate(id); var m = motes[id]; let g = vec2f(G); var at = m.at.xy; var was = m.at;
    // У частицы свой срок: она разгорается, живёт и гаснет, поэтому не мигает.
    var life = m.speed.z - w.dt;
    if (w.isNew != 0 || life <= 0.0) {
        let j = jet(i32(v.z * 6.99)); let isJet = u.w < 0.35;
        // Облачко у самого сопла: густое в середине, без краёв.
        let spot = vec2f(cos(v.x * 6.2832), sin(v.x * 6.2832)) * sqrt(-2.0 * log(v.y + 0.0001)) * j.r * 0.4;
        at = select(v.xy, fract((j.at + spot) / g), isJet); m.at.w = 0.0; was = vec4f(at, 0.0, 0.0); life = 1.5 + 4.0 * v.w;
    }
    let half_ = flow(at * g + flow(at * g).xy * w.dt * 0.5);
    let next_ = fract(at + half_.xy * w.dt / g);
    if (any(abs(next_ - at) > vec2f(0.2))) { was = vec4f(next_, 0.0, 0.0); }
    let fast = length(half_.xy) / 130.0;
    let heat = smoothstep(0.0, 0.8, life) * (0.03 + 1.3 * fast * fast / (0.5 + fast * fast) + 0.3 * min(abs(half_.w) * 0.02, 1.0));
    motes[id] = Mote(vec4f(next_, 0.0, m.at.w + (heat - m.at.w) * min(w.dt * 3.0, 1.0)), vec4f(half_.xy, life, 0.0), was);
}
` };
